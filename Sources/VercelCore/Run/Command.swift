import Foundation

/// One process to run: the tool by its full path, its words, where, what it reads on standard input, and how long it
/// may take. `label` is the command as a person would type it (`vercel ls site --json`), with no path and no global
/// flag: what a note shows and what a recorded run is matched by.
public struct Command: Sendable, Equatable {
    public var label: String
    public var executable: String
    public var arguments: [String]
    public var directory: String?
    /// Written to the process's standard input, then closed. Nil closes it at once, so nothing can wait on a prompt.
    /// A secret travels here and nowhere else: never in `arguments`, never in `label`.
    public var input: String?
    public var seconds: Double

    public init(label: String, executable: String, arguments: [String], directory: String? = nil, input: String? = nil, seconds: Double = 120) {
        self.label = label; self.executable = executable; self.arguments = arguments; self.directory = directory
        self.input = input; self.seconds = seconds
    }
}

/// How a process ended. `timedOut` means it gave no answer in its time and was ended.
public struct CommandResult: Sendable, Equatable {
    public var status: Int32
    public var stdout: String
    public var stderr: String
    public var timedOut: Bool

    public init(status: Int32 = 0, stdout: String = "", stderr: String = "", timedOut: Bool = false) {
        self.status = status; self.stdout = stdout; self.stderr = stderr; self.timedOut = timedOut
    }
}

/// Runs a process. The one door every CLI call and every git call goes through, so tests answer with recorded outputs.
public protocol CommandRunning: Sendable {
    func run(_ command: Command) async -> CommandResult
}
