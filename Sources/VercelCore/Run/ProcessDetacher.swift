import Darwin
import Foundation

/// Starts a real process that outlives the call: in a session of its own, its standard input `/dev/null`, both its
/// streams into a file, no other descriptor of this process inherited.
///
/// PIN: A SESSION OF ITS OWN (2026-12-06). A host runs a call in a process group it ends once the call answers or is
/// cancelled (Granite's `AgentChild` signals the whole group). A sign-in the person finishes after the call has
/// answered must outlive that, so it is started with `POSIX_SPAWN_SETSID`, and it holds none of the call's pipes, so
/// the host sees the call end when it ends.
public struct ProcessDetacher: Detaching {
    /// The environment the process starts in; a command's own secrets are added to it.
    public let environment: [String: String]

    public init(environment: [String: String] = ProcessInfo.processInfo.environment) { self.environment = environment }

    public func start(_ command: Command, log: String) throws -> DetachedProcess {
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_addopen(&actions, 1, log, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
        posix_spawn_file_actions_adddup2(&actions, 1, 2)
        if let directory = command.directory { posix_spawn_file_actions_addchdir_np(&actions, directory) }

        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        var unblocked = sigset_t()
        sigemptyset(&unblocked)
        posix_spawnattr_setsigmask(&attributes, &unblocked)
        var defaults = sigset_t()
        sigemptyset(&defaults)
        for signal in [SIGTERM, SIGINT, SIGHUP, SIGQUIT, SIGPIPE] { sigaddset(&defaults, signal) }
        posix_spawnattr_setsigdefault(&attributes, &defaults)
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF))

        let environment = command.secrets.reduce(into: environment) { $0[$1.name] = $1.value }
        let argv = ([command.executable] + command.arguments).map { strdup($0) } + [nil]
        let envp = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { argv.forEach { free($0) }; envp.forEach { free($0) } }

        var pid: pid_t = 0
        let status = posix_spawn(&pid, command.executable, &actions, &attributes, argv, envp)
        guard status == 0 else {
            throw VercelError.device("`\(command.label)` could not be started (\(String(cString: strerror(status)))).")
        }
        // Reaped on a thread of its own, so no process is left behind as a zombie while this one lives; once this one
        // has gone, the system reaps it.
        Thread.detachNewThread {
            var raw: Int32 = 0
            while waitpid(pid, &raw, 0) < 0 && errno == EINTR {}
        }
        return DetachedProcess(pid: pid, started: Self.started(pid))
    }

    public func alive(_ process: DetachedProcess) -> Bool {
        guard process.pid > 0, kill(process.pid, 0) == 0 || errno == EPERM else { return false }
        guard let started = process.started else { return true }
        return Self.started(process.pid).map { abs($0 - started) < 0.001 } ?? false
    }

    public func end(_ process: DetachedProcess) {
        guard alive(process) else { return }
        // The session leader's group holds what it started (npx starts the CLI as a child).
        kill(-process.pid, SIGTERM)
    }

    /// When the system says the process started; nil when it is gone or could not be read.
    static func started(_ pid: pid_t) -> Double? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1_000_000
    }
}
