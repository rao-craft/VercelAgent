import Foundation

/// Runs a real process in a given environment (and the secrets its command holds), with its standard input closed (or fed
/// once and closed) and a time limit.
/// A process that does not answer in its time is ended, then killed: a CLI that waits on a prompt or a dead network
/// never holds a call.
public struct ProcessRunner: CommandRunning {
    public let environment: [String: String]

    public init(environment: [String: String] = ProcessInfo.processInfo.environment) { self.environment = environment }

    public func run(_ command: Command) async -> CommandResult {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async { continuation.resume(returning: Self.launch(command, environment: environment)) }
        }
    }

    static func launch(_ command: Command, environment: [String: String]) -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: command.executable)
        process.arguments = command.arguments
        process.environment = command.secrets.reduce(into: environment) { $0[$1.name] = $1.value }
        if let directory = command.directory { process.currentDirectoryURL = URL(fileURLWithPath: directory, isDirectory: true) }
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        let input: Pipe? = command.input == nil ? nil : Pipe()
        process.standardInput = input ?? FileHandle.nullDevice
        let stdout = Reader(out.fileHandleForReading), stderr = Reader(err.fileHandleForReading)
        let ended = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in ended.signal() }
        do {
            try process.run()
        } catch {
            try? out.fileHandleForWriting.close()
            try? err.fileHandleForWriting.close()
            return CommandResult(status: 127, stderr: "\(command.label): could not be started (\(error.localizedDescription))")
        }
        if let input, let text = command.input {
            // PIN: a write to a process that already left raises SIGPIPE; the write is done on its own thread and its
            // failure ignored, so a CLI that refuses before reading never takes this process down.
            signal(SIGPIPE, SIG_IGN)
            DispatchQueue.global().async {
                try? input.fileHandleForWriting.write(contentsOf: Data(text.utf8))
                try? input.fileHandleForWriting.close()
            }
        }
        var timedOut = false
        if ended.wait(timeout: .now() + command.seconds) == .timedOut {
            timedOut = true
            process.terminate()
            if ended.wait(timeout: .now() + 3) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                _ = ended.wait(timeout: .now() + 2)
            }
        }
        // PIN: a child of the CLI (npx starts one) may hold the pipe open after the CLI left; each pipe is read to its
        // end for two seconds more, and what is there by then is the answer.
        return CommandResult(status: timedOut ? 124 : process.terminationStatus, stdout: stdout.text(waiting: 2), stderr: stderr.text(waiting: 2),
                             timedOut: timedOut)
    }

    /// One pipe read to its end on a thread of its own, so a process that writes more than a pipe holds never stalls
    /// and what it wrote stays in its order.
    private final class Reader: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        private let ended = DispatchSemaphore(value: 0)

        init(_ handle: FileHandle) {
            Thread.detachNewThread { [self] in
                let descriptor = handle.fileDescriptor
                var buffer = [UInt8](repeating: 0, count: 65_536)
                while true {
                    let count = read(descriptor, &buffer, buffer.count)
                    if count <= 0 { break }
                    lock.withLock { data.append(buffer, count: count) }
                }
                ended.signal()
            }
        }

        func text(waiting seconds: Double) -> String {
            _ = ended.wait(timeout: .now() + seconds)
            return lock.withLock { String(decoding: data, as: UTF8.self) }
        }
    }
}
