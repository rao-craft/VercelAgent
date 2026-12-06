import Foundation

/// A sign-in the agent started and the person has not finished: the CLI's `login` running on its own, the process,
/// when it started, and the page it gave. Kept as `login.json` in the folder the host keeps for the agent, with what
/// the CLI printed beside it in `login.log`; both go once the CLI is signed in or the sign-in has ended.
public struct LoginState: Codable, Sendable, Equatable {
    public var format = "vercel-login/1"
    public var process: DetachedProcess
    /// When the agent started it.
    public var started: String
    /// The page it gave, once it has.
    public var url: String?
    public var code: String?

    public init(process: DetachedProcess, started: String, url: String? = nil, code: String? = nil) {
        self.process = process; self.started = started; self.url = url; self.code = code
    }

    /// The folder a sign-in is kept in: the host's folder for the agent, else one of the agent's own in this user's
    /// temporary folder.
    public static func folder(_ support: String?) -> String {
        support ?? (NSTemporaryDirectory() as NSString).appendingPathComponent("vercel-agent")
    }

    static func file(_ folder: String) -> String { (folder as NSString).appendingPathComponent("login.json") }

    /// Where the CLI's output goes.
    public static func log(_ folder: String) -> String { (folder as NSString).appendingPathComponent("login.log") }

    public static func read(_ folder: String) -> LoginState? {
        guard let data = FileManager.default.contents(atPath: file(folder)) else { return nil }
        return try? JSONDecoder().decode(LoginState.self, from: data)
    }

    /// What the CLI has printed so far.
    public static func printed(_ folder: String) -> String {
        FileManager.default.contents(atPath: log(folder)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    public func write(to folder: String) {
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(self) { try? data.write(to: URL(fileURLWithPath: Self.file(folder)), options: .atomic) }
    }

    public static func clear(_ folder: String) {
        try? FileManager.default.removeItem(atPath: file(folder))
        try? FileManager.default.removeItem(atPath: log(folder))
    }

    /// Seconds since it started, by `now`.
    func age(at now: Date) -> Double {
        ISO8601DateFormatter().date(from: started).map { now.timeIntervalSince($0) } ?? .infinity
    }
}
