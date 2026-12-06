import Foundation
import XCTest
@testable import VercelCore

/// A recorded answer of the CLI: `Tests/Fixtures/vercel/<name>.json`, as `Tests/Fixtures/record.py` wrote it.
enum Recorded {
    struct File: Decodable {
        var command: String
        var status: Int32
        var stdout: String
        var stderr: String
    }

    static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures/vercel", isDirectory: true)

    static func file(_ name: String) -> File {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(name + ".json")), let file = try? JSONDecoder().decode(File.self, from: data) else {
            fatalError("no recorded answer named \(name)")
        }
        return file
    }

    static func result(_ name: String) -> CommandResult {
        let file = file(name)
        return CommandResult(status: file.status, stdout: file.stdout, stderr: file.stderr)
    }
}

/// Answers each command with what was recorded for it. A command is matched by its label (`vercel ls site --json`),
/// whole, or by a pattern that ends in `*`; the longest match answers. Several answers for one label are given in
/// turn and the last one stays. A command nobody recorded fails and is kept in `unanswered`.
final class FakeRunner: CommandRunning, @unchecked Sendable {
    typealias Handler = @Sendable (Command) -> CommandResult

    private let lock = NSLock()
    private var rules: [String: [Handler]] = [:]
    private var ran: [Command] = []
    private var missed: [String] = []

    var commands: [Command] { lock.withLock { ran } }
    var labels: [String] { commands.map(\.label) }
    var vercel: [String] { labels.filter { $0.hasPrefix("vercel ") } }
    var unanswered: [String] { lock.withLock { missed } }

    func on(_ label: String, _ results: CommandResult...) {
        lock.withLock { rules[label] = results.map { result in { _ in result } } }
    }

    func on(_ label: String, do handler: @escaping Handler) {
        lock.withLock { rules[label] = [handler] }
    }

    /// The recorded answers, each under the command it was recorded from.
    func recorded(_ names: String...) {
        for name in names { on(Recorded.file(name).command, Recorded.result(name)) }
    }

    /// One command answered by several recordings in turn.
    func inTurn(_ label: String, _ names: String...) {
        lock.withLock { rules[label] = names.map { name in { _ in Recorded.result(name) } } }
    }

    func git(_ words: String, _ said: String = "", status: Int32 = 0) {
        on("git " + words, CommandResult(status: status, stdout: said.isEmpty ? "" : said + "\n"))
    }

    func run(_ command: Command) async -> CommandResult {
        let handler: Handler? = lock.withLock {
            ran.append(command)
            let matches = rules.keys.filter { $0 == command.label || ($0.hasSuffix("*") && command.label.hasPrefix($0.dropLast())) }
            guard let key = matches.max(by: { $0.count < $1.count }), var answers = rules[key], let first = answers.first else {
                missed.append(command.label)
                return nil
            }
            if answers.count > 1 {
                answers.removeFirst()
                rules[key] = answers
            }
            return first
        }
        return handler?(command) ?? CommandResult(status: 1, stderr: "Error: no recorded answer for `\(command.label)`\n")
    }
}

/// The outside, answered from a table by address. An address nobody recorded does not answer.
final class FakeHTTP: HTTPChecking, @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [String: HTTPAnswer] = [:]
    private var seen: [String] = []

    var asked: [String] { lock.withLock { seen } }

    func on(_ address: String, _ status: Int, _ body: String = "", server: String? = "Vercel") {
        lock.withLock { answers[address] = HTTPAnswer(status: status, body: body, server: server) }
    }

    func get(_ url: URL, seconds: Double) async -> HTTPAnswer {
        lock.withLock {
            seen.append(url.absoluteString)
            return answers[url.absoluteString] ?? HTTPAnswer(error: "no recorded answer")
        }
    }
}

/// A clock that jumps: a wait moves the time and takes none.
final class FakeClock: VercelClock, @unchecked Sendable {
    private let lock = NSLock()
    private var time = Date(timeIntervalSince1970: 1_800_000_000)
    private var waits: [Double] = []

    var sleeps: [Double] { lock.withLock { waits } }
    var waited: Double { sleeps.reduce(0, +) }

    func now() -> Date { lock.withLock { time } }

    func sleep(_ seconds: Double) async throws {
        lock.withLock {
            time = time.addingTimeInterval(seconds)
            waits.append(seconds)
        }
    }
}

/// The tools on the made-up PATH, by name: a test, or a command it answers (an install), changes them.
final class Tools: @unchecked Sendable {
    private let lock = NSLock()
    private var names: Set<String>
    init(_ names: Set<String>) { self.names = names }
    var all: Set<String> {
        get { lock.withLock { names } }
        set { lock.withLock { names = newValue } }
    }
    func contains(_ name: String) -> Bool { lock.withLock { names.contains(name) } }
}

/// Starts nothing: a sign-in "started" here prints what the test says into its log, and is alive until the test ends it.
final class FakeDetacher: Detaching, @unchecked Sendable {
    private let lock = NSLock()
    private var running: Set<Int32> = []
    private var next: Int32 = 4000
    private var commands: [Command] = []
    /// What the next process prints into its log when it starts; nil prints nothing.
    var prints: String? = "\n  Visit https://vercel.com/oauth/device?user_code=WDJB-MJHT\n\nWaiting for authentication...\n"
    /// Whether the next process is still running once it has printed.
    var stays = true

    var started: [Command] { lock.withLock { commands } }
    var ended: [Int32] = []

    func start(_ command: Command, log: String) throws -> DetachedProcess {
        try Data((prints ?? "").utf8).write(to: URL(fileURLWithPath: log))
        return lock.withLock {
            commands.append(command)
            next += 1
            if stays { running.insert(next) }
            return DetachedProcess(pid: next, started: Double(next))
        }
    }

    func alive(_ process: DetachedProcess) -> Bool { lock.withLock { running.contains(process.pid) } }

    func end(_ process: DetachedProcess) {
        lock.withLock {
            if running.remove(process.pid) != nil { ended.append(process.pid) }
        }
    }

    /// The process leaves on its own, as a CLI does once the person approves or the code runs out.
    func leave(_ pid: Int32) { _ = lock.withLock { running.remove(pid) } }
}

final class Lines: @unchecked Sendable {
    private let lock = NSLock()
    private var said: [String] = []
    var all: [String] { lock.withLock { said } }
    func say(_ line: String) { lock.withLock { said.append(line) } }
}

/// One made-up site and everything a call touches: mara, in the teams `tidewater` and `quill-press`, with the project
/// `tidewater-site` connected to github.com/tidewater/tidewater-site.
final class World {
    static let first = String(repeating: "1", count: 40)
    static let feature = String(repeating: "2", count: 40)
    static let broken = String(repeating: "3", count: 40)
    static let fixed = String(repeating: "4", count: 40)
    static let live = "https://tidewater-site.vercel.app"

    let runner = FakeRunner()
    let http = FakeHTTP()
    let clock = FakeClock()
    let notes = Lines()
    let detacher = FakeDetacher()
    let folder: URL
    let support: URL
    let toolbox = Tools(["vercel", "git"])
    var tools: Set<String> {
        get { toolbox.all }
        set { toolbox.all = newValue }
    }
    var environment: [String: String] = [:]
    /// The token the host holds for the agent, when the test gives one.
    var token: String?

    init(file: StaticString = #filePath, line: UInt = #line) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("vercel-core-tests-\(UUID().uuidString)", isDirectory: true)
        folder = root.appendingPathComponent("tidewater-site", isDirectory: true)
        support = root.appendingPathComponent("support", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        runner.recorded("whoami")
    }

    deinit { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }

    var run: VercelRun {
        let tools = toolbox
        let finder = ToolFinder(environment: ["PATH": "/made/up/bin"], isExecutable: {
            $0.hasPrefix("/made/up/bin/") ? tools.contains(($0 as NSString).lastPathComponent) : tools.contains($0)
        })
        return VercelRun(runner: runner, http: http, clock: clock, finder: finder, environment: environment,
                         token: HeldSecret(VercelCLI.tokenName, token), detacher: detacher, note: notes.say)
    }

    func request(_ action: VercelAction? = nil, moment: VercelMoment? = nil, ask: String? = nil, _ fill: (inout VercelRequest) -> Void = { _ in }) -> VercelRequest {
        var request = VercelRequest(action: action, directory: folder.path, ask: ask, moment: moment, support: support.path)
        fill(&request)
        return request
    }

    /// The call's answer, held to the tables its action is declared from (`VercelOutcome.breaks`).
    func call(_ action: VercelAction? = nil, moment: VercelMoment? = nil, ask: String? = nil, file: StaticString = #filePath, line: UInt = #line,
              _ fill: (inout VercelRequest) -> Void = { _ in }) async throws -> VercelOutcome {
        let request = request(action, moment: moment, ask: ask, fill)
        let outcome = try await run.run(request)
        XCTAssertEqual(outcome.breaks(request.resolved), [], "the answer keeps its action's declaration", file: file, line: line)
        return outcome
    }

    /// The refusal a call ends in; fails the test when it is answered.
    func refusal(_ action: VercelAction? = nil, moment: VercelMoment? = nil, ask: String? = nil, file: StaticString = #filePath, line: UInt = #line,
                 _ fill: (inout VercelRequest) -> Void = { _ in }) async -> VercelError? {
        do {
            let outcome = try await call(action, moment: moment, ask: ask, file: file, line: line, fill)
            XCTFail("answered instead of refused: \(outcome.notes)", file: file, line: line)
            return nil
        } catch let error as VercelError {
            return error
        } catch {
            XCTFail("\(error)", file: file, line: line)
            return nil
        }
    }

    /// The folder linked to tidewater/tidewater-site, as `vercel link` writes it.
    func link(project: String = "tidewater-site", id: String = "prj_91e88231922dbc7d1e61cf65", team: String = "team_tidewater") {
        write(".vercel/project.json", "{\"projectId\":\"\(id)\",\"orgId\":\"\(team)\",\"projectName\":\"\(project)\"}")
    }

    func write(_ name: String, _ text: String) {
        let file = folder.appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(text.utf8).write(to: file)
    }

    func read(_ name: String) -> String? {
        (try? Data(contentsOf: folder.appendingPathComponent(name))).map { String(decoding: $0, as: UTF8.self) }
    }

    /// The folder's git, as it answers: its head, its branch, its remote, whether the head is pushed.
    func git(head: String = World.fixed, branch: String = "main", remote: String? = "https://github.com/tidewater/tidewater-site.git", pushed: Bool = true) {
        runner.git("rev-parse HEAD", head)
        runner.git("symbolic-ref --short -q HEAD", branch)
        runner.git("config --get branch.\(branch).remote", "origin")
        if let remote { runner.git("config --get remote.origin.url", remote) } else { runner.git("config --get remote.origin.url", status: 1) }
        runner.git("branch -r --contains \(head)", pushed ? "  origin/\(branch)" : "")
    }

    /// The live address and its health route, as a visitor gets them.
    func live(_ status: Int = 200, health: Int = 200, says: String = "{\"ok\": true, \"commit\": \"\(World.fixed)\", \"env\": {\"NEXT_PUBLIC_API_URL\": true}}", at address: String = World.live) {
        http.on(address, status, "<h1>Tidewater, fixed</h1>")
        http.on(address + "/api/health", health, says)
    }
}

extension VercelOutcome {
    /// Everything the answer says, as one text: what a value must never be found in.
    var everything: String {
        let facts = (try? JSONEncoder().encode(self.facts)).map { String(decoding: $0, as: UTF8.self) } ?? ""
        return ([facts] + notes + problems.map(\.text) + made.map(\.name) + expected.map(\.name) + paths).joined(separator: "\n")
    }
}

extension World {
    /// The `ls` recording, kept to the deployments a commit made and said for another commit or id when asked.
    static func listing(commit: String, as other: String? = nil) -> CommandResult {
        let file = Recorded.file("ls")
        guard var listing = (try? JSONSerialization.jsonObject(with: Data(file.stdout.utf8))) as? [String: Any],
              let rows = listing["deployments"] as? [[String: Any]] else { fatalError("the ls recording is not a listing") }
        listing["deployments"] = rows.filter { (($0["meta"] as? [String: Any])?["githubCommitSha"] as? String) == commit }
        let data = (try? JSONSerialization.data(withJSONObject: listing, options: [.prettyPrinted])) ?? Data()
        var text = String(decoding: data, as: UTF8.self)
        if let other { text = text.replacingOccurrences(of: commit, with: other) }
        return CommandResult(stdout: text + "\n")
    }

    /// A recording said of another deployment: the same answer under another id.
    static func recorded(_ name: String, _ id: String, as other: String) -> CommandResult {
        let file = Recorded.file(name)
        let short = String(id.dropFirst(4)), otherShort = String(other.dropFirst(4))
        func renamed(_ text: String) -> String { text.replacingOccurrences(of: id, with: other).replacingOccurrences(of: "-\(short)-", with: "-\(otherShort)-") }
        return CommandResult(status: file.status, stdout: renamed(file.stdout), stderr: renamed(file.stderr))
    }

    /// The label of the listing a watch asks for.
    static func listed(_ commit: String, limit: Int = 5) -> String { "vercel ls tidewater-site --json --limit \(limit) --meta githubCommitSha=\(commit)" }
}
