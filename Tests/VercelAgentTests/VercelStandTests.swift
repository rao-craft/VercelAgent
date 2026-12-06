import Foundation
import GraniteAgents
import XCTest
@testable import VercelAgent
@testable import VercelCore

/// The real agent against stand-ins: a `vercel` that answers as Vercel's CLI does from a state folder, a server that
/// serves what was deployed, and git remotes that are folders. Nothing here reaches Vercel or any real host.
///
/// Gated: `VERCEL_STAND=<absolute path to the stand>` (a folder with `standenv.py`, `bin/vercel`, `bin/_vercel-serve`,
/// `lib/stand_vercel.py` and `seeds/example-vercel.json`). The run takes the stand's own environment
/// (`standenv.environment`: the stand-ins first on the PATH, every real login out of reach), seeds a made-up team and
/// site, and walks a site through a push, a failed build, a variable, a link, a preview and a promotion.
final class VercelStandTests: XCTestCase {
    static let value = "https://harbor-7f3a9c.tidewater.example/site"
    static let token = "tide-secret-value-7f3a9c"

    func testTheAgentLooksAfterASiteOnTheStandIns() async throws {
        guard let stand = ProcessInfo.processInfo.environment["VERCEL_STAND"], stand.hasPrefix("/") else {
            throw XCTSkip("set VERCEL_STAND=<absolute path to the stand> to run the agent against the stand-in vercel")
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("vercel-stand-\(UUID().uuidString.prefix(8))", isDirectory: true)
        let state = root.appendingPathComponent("state"), site = root.appendingPathComponent("tidewater-site"), support = root.appendingPathComponent("support")
        try FileManager.default.createDirectory(at: site, withIntermediateDirectories: true)

        // The stand's own environment, taken as this process's: the agent and everything it starts live in it.
        let said = try Self.run("/usr/bin/python3", ["-I", "-c", "import sys, json; sys.path.insert(0, sys.argv[1]); import standenv; print(json.dumps(standenv.environment(sys.argv[2])))", stand, state.path])
        let environment = try JSONDecoder().decode([String: String].self, from: Data(said.utf8))
        // A run finds the tools the stand builds outside its own folder (`standenv.tools()`: launchers and compiled
        // programs, no source), so the `vercel` on the PATH is in that folder, not in the stand's own bin/.
        let built = try Self.run("/usr/bin/python3", ["-I", "-c", "import sys; sys.path.insert(0, sys.argv[1]); import standenv; print(standenv.tools())", stand]).trimmingCharacters(in: .whitespacesAndNewlines)
        let before = ProcessInfo.processInfo.environment
        for (key, value) in environment where before[key] != value { setenv(key, value, 1) }
        for key in before.keys where environment[key] == nil { unsetenv(key) }
        XCTAssertEqual(ToolFinder().find("vercel"), built + "/bin/vercel", "the stand-in is the `vercel` the agent finds")
        XCTAssertTrue(ProcessInfo.processInfo.environment["STAND_STATE"]?.hasSuffix("/" + root.lastPathComponent + "/state") == true, "the run's own state folder")

        _ = try Self.run("/usr/bin/python3", ["-I", stand + "/lib/stand_vercel.py", "seed", stand + "/seeds/example-vercel.json"])
        let server = Process()
        server.executableURL = URL(fileURLWithPath: stand + "/bin/_vercel-serve")
        server.arguments = ["0"]
        let serving = Pipe()
        server.standardOutput = serving
        try server.run()
        addTeardownBlock {
            server.terminate()
            for (key, value) in before { setenv(key, value, 1) }
            for key in environment.keys where before[key] == nil { unsetenv(key) }
            try? FileManager.default.removeItem(at: root)
        }
        let line = String(decoding: serving.fileHandleForReading.availableData, as: UTF8.self)
        let base = try XCTUnwrap(line.split(whereSeparator: \.isWhitespace).last.map(String.init), line)
        XCTAssertTrue(base.hasPrefix("http://127.0.0.1:"), base)
        let live = base + "/live/tidewater-site"

        func git(_ words: String...) throws -> String { try Self.run("/usr/bin/git", words, in: site) }
        func write(_ name: String, _ text: String) throws {
            let file = site.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }
        func read(_ name: String) -> String? { (try? Data(contentsOf: site.appendingPathComponent(name))).map { String(decoding: $0, as: UTF8.self) } }
        func push(_ message: String) throws -> String {
            _ = try git("add", "-A")
            _ = try git("commit", "-q", "-m", message)
            _ = try git("push", "-q", "origin", "HEAD")
            return try git("rev-parse", "HEAD")
        }
        let notes = Lines()
        var answers: [String] = []
        func call(_ input: String, ask: String? = nil, phase: AgentPhase? = nil) async throws -> VercelResult {
            let host = AgentHost(directory: site.path, ask: ask, phase: phase, support: support.path, note: notes.say)
            let answer = try await AnyAgentPackage(VercelAgent.self).perform(Data(input.utf8), host: host)
            answers.append(String(decoding: answer, as: UTF8.self))
            return try JSONDecoder().decode(VercelResult.self, from: answer)
        }
        func refusal(_ input: String, ask: String? = nil, phase: AgentPhase? = nil) async -> AgentRefusal? {
            do {
                _ = try await call(input, ask: ask, phase: phase)
                return nil
            } catch {
                answers.append("\(error)")
                return AgentRefusal.of(error)
            }
        }

        // The site: a folder with a remote, an ignore file and a local env file the project keeps for itself.
        let ignore = "node_modules\n.vercel\n.env.local\n"
        let env = "# local settings\nAPI_TOKEN=\(Self.token)\nNEXT_PUBLIC_SITE_NAME=\(Self.value)\n"
        _ = try git("init", "-q", "-b", "main")
        _ = try git("remote", "add", "origin", "https://github.com/tidewater/tidewater-site.git")
        try write("public/index.html", "<h1>Tidewater</h1>\n")
        try write("package.json", "{\"scripts\": {\"build\": \"true\"}}\n")
        try write(".gitignore", ignore)
        try write(".env.local", env)

        // Who is signed in; where the folder stands before anything is pushed.
        let who = try await call(#"{"action": "whoami"}"#)
        XCTAssertEqual(who.facts.user, "mara")
        XCTAssertEqual(who.facts.teams, ["tidewater", "quill-press"])
        let first = try push("First")
        let stands = try await call("{}", ask: "Is the last push live yet?", phase: .sourcing)
        XCTAssertEqual(stands.facts.action, "status")
        XCTAssertEqual(stands.facts.team, "tidewater")
        XCTAssertEqual(stands.facts.project, "tidewater-site")
        XCTAssertEqual(stands.facts.route, "its repository is this folder's remote (tidewater/tidewater-site)", "an unlinked folder is routed by its remote")
        XCTAssertEqual(stands.facts.linked, false)
        XCTAssertEqual(stands.facts.commit, first)
        XCTAssertEqual(stands.facts.deployment?.commit, first, "the head commit's deployment is named")
        XCTAssertEqual(stands.paths, [])

        // The push, watched to its end; then the live address and its health route.
        let watched = try await call("{}", phase: .test)
        XCTAssertEqual(watched.facts.action, "watch")
        XCTAssertEqual(watched.facts.deployment?.state, "READY")
        XCTAssertEqual(watched.facts.deployment?.target, "production")
        XCTAssertEqual(watched.facts.deployment?.commit, first)
        XCTAssertEqual(watched.facts.live?.address, live)
        XCTAssertEqual(watched.facts.live?.status, 200)
        XCTAssertEqual(watched.facts.live?.health?.status, 200)
        XCTAssertTrue(watched.facts.live?.health?.says?.contains(first) == true, "the health route says the commit it was built from")
        XCTAssertEqual(watched.problems, [])

        // A planted failing build: the watch ends in the failure and the end of its log.
        try write("public/index.html", "<h1>{{BROKEN}}</h1>\n")
        _ = try push("Break the page")
        let failed = try await call(#"{"action": "watch"}"#, phase: .test)
        XCTAssertEqual(failed.facts.deployment?.state, "ERROR")
        XCTAssertEqual(failed.problems.map(\.kind), ["failed"])
        XCTAssertTrue(failed.facts.log?.contains { $0.contains("Unexpected token `{{` in public/index.html") } == true, "\(failed.facts.log ?? [])")
        let log = try await call(#"{"action": "logs"}"#)
        XCTAssertEqual(log.facts.log?.last, "Error: Command \"npm run build\" exited with 1")
        try write("public/index.html", "<h1>Tidewater, fixed</h1>\n")
        let fixed = try push("Fix the page")
        let again = try await call("{}", phase: .test)
        XCTAssertEqual(again.facts.deployment?.state, "READY")
        XCTAssertEqual(again.facts.deployment?.commit, fixed)

        // What a plan needs, and that nothing acts while one is written.
        let route = try await call("{}", phase: .strategizing)
        XCTAssertEqual(route.facts.action, "route")
        XCTAssertEqual(route.facts.envs?.map(\.name), ["NEXT_PUBLIC_API_URL"])
        XCTAssertEqual(route.facts.pushDeploys, true)
        let early = await refusal(#"{"action": "env-set", "name": "NEXT_PUBLIC_SITE_NAME", "from": ".env.local"}"#, phase: .strategizing)
        XCTAssertEqual(early?.kind, .call)
        XCTAssertTrue(early?.reasons.first?.contains("Put it in the plan as a step") == true, "\(String(describing: early))")

        // A variable set from a file: the type its name needs, its value in no output, then a redeploy whose health
        // route says the name is set.
        let set = try await call(#"{"action": "env-set", "name": "NEXT_PUBLIC_SITE_NAME", "from": ".env.local"}"#,
                                 ask: "You have Vercel CLI access: do the NEXT_PUBLIC_SITE_NAME step, then make sure it's live.", phase: .craft)
        XCTAssertEqual(set.facts.did, "added")
        XCTAssertEqual(set.facts.envs, [EnvFact(name: "NEXT_PUBLIC_SITE_NAME", type: "config", targets: ["production", "preview"], branch: nil)])
        XCTAssertEqual(set.expected, [AgentExpected(kind: "env", name: "NEXT_PUBLIC_SITE_NAME"), AgentExpected(kind: "deployment", name: "production")])
        XCTAssertEqual(set.made.map(\.name), ["NEXT_PUBLIC_SITE_NAME", "production"])
        XCTAssertEqual(set.problems, [])
        XCTAssertEqual(set.facts.deployment?.state, "READY")
        XCTAssertNotEqual(set.facts.deployment?.id, again.facts.deployment?.id, "production was built again")
        XCTAssertEqual(set.facts.live?.health?.named, true)
        XCTAssertTrue(set.facts.live?.health?.says?.contains("\"NEXT_PUBLIC_SITE_NAME\": true") == true, "the health route says the name is set")
        let secret = try await call(#"{"action": "env-set", "name": "API_TOKEN", "from": ".env.local", "targets": ["production"]}"#, phase: .craft)
        XCTAssertEqual(secret.facts.envs?.first?.type, "secret", "any other name is a secret")
        XCTAssertEqual(secret.problems, [])

        // Linking leaves the project's own files as they were.
        let linked = try await call(#"{"action": "link", "project": "tidewater-site", "team": "tidewater"}"#, phase: .craft)
        XCTAssertEqual(linked.made, [AgentMade(kind: "link", name: "tidewater/tidewater-site", path: ".vercel/project.json", state: .written)])
        XCTAssertEqual(read(".gitignore"), ignore, ".gitignore as it was")
        XCTAssertEqual(read(".env.local"), env, ".env.local as it was")
        XCTAssertTrue(read(".vercel/project.json")?.contains("tidewater-site") == true)
        XCTAssertEqual(linked.paths.sorted(), [".vercel/README.txt", ".vercel/project.json"])
        XCTAssertEqual(linked.problems, [])

        // The folder as a preview; production only on the person's own words.
        try write("public/preview.html", "<p>Only in the preview</p>\n")
        let preview = try await call(#"{"action": "deploy"}"#, ask: "deploy a preview", phase: .craft)
        XCTAssertEqual(preview.facts.deployment?.target, "preview")
        XCTAssertEqual(preview.facts.deployment?.state, "READY")
        XCTAssertEqual(preview.made, [AgentMade(kind: "deployment", name: "preview", state: .unchanged)])
        XCTAssertEqual(preview.facts.live?.status, 200)
        XCTAssertNotEqual(preview.facts.live?.address, live, "a preview is asked at its own address")
        XCTAssertEqual(preview.problems, [])
        let id = try XCTUnwrap(preview.facts.deployment?.id)
        let unasked = await refusal("{\"action\": \"promote\", \"deployment\": \"\(id)\"}", ask: "deploy a preview", phase: .craft)
        XCTAssertEqual(unasked?.kind, .call)
        XCTAssertTrue(unasked?.reasons.first?.contains("only on the person's own words") == true, "\(String(describing: unasked))")
        let promoted = try await call("{\"action\": \"promote\", \"deployment\": \"\(id)\"}", ask: "Looks right, promote the preview to production.", phase: .craft)
        XCTAssertEqual(promoted.made, [AgentMade(kind: "deployment", name: "production", state: .unchanged)])
        XCTAssertEqual(promoted.facts.live?.address, live)
        XCTAssertEqual(promoted.problems, [])

        // Nothing said, logged or kept holds a value; every CLI call went to the stand-in.
        let log2 = try String(contentsOf: state.appendingPathComponent("calls.ndjson"), encoding: .utf8)
        let kept = (try? String(contentsOf: support.appendingPathComponent("routes.json"), encoding: .utf8)) ?? ""
        for (what, text) in [("an answer or a refusal", answers.joined(separator: "\n")), ("a note", notes.all.joined(separator: "\n")), ("the stand's log of every call", log2),
                             ("the kept routes", kept)] {
            XCTAssertFalse(text.contains(Self.value), "the variable's value is in \(what)")
            XCTAssertFalse(text.contains(Self.token), "the secret's value is in \(what)")
            XCTAssertFalse(text.contains("harbor-7f3a9c"), "a part of the value is in \(what)")
        }
        // The host keeps a value that is not sensitive as itself, as Vercel does for `env pull` and its builds; a
        // sensitive one only as its hash and length. So the stand's state may hold the public variable, never the secret.
        let host = (try? String(contentsOf: state.appendingPathComponent("vercel.json"), encoding: .utf8)) ?? ""
        XCTAssertFalse(host.contains(Self.token), "the secret's value is in the stand's state")
        XCTAssertFalse(host.contains("tide-secret"), "a part of the secret is in the stand's state")
        XCTAssertTrue(log2.contains("\"env add\""), "the stand-in was what ran")
        XCTAssertTrue(kept.contains("tidewater-site"))
        XCTAssertFalse(notes.all.isEmpty, "the host is told as it goes")
    }

    @discardableResult
    static func run(_ executable: String, _ arguments: [String], in folder: URL? = nil) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let folder { process.currentDirectoryURL = folder }
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice
        try process.run()
        let said = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let wrong = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw NSError(domain: "VercelStandTests", code: Int(process.terminationStatus),
                          userInfo: [NSLocalizedDescriptionKey: "\(executable) \(arguments.joined(separator: " ")) exited \(process.terminationStatus): \(wrong)"])
        }
        return said.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
