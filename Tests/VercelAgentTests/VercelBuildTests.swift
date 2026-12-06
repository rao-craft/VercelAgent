import Foundation
import GraniteAgents
import XCTest
@testable import VercelAgent
@testable import VercelCore

/// The package installed as Craft installs it (Granite's `AgentInstaller`: a runner of one executable, built in
/// release) and called over the wire in a process of its own. Gated (`VERCEL_BUILD=1`): a build takes a minute.
final class VercelBuildTests: XCTestCase {
    func testTheInstalledRunnerAnswersOverTheWire() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["VERCEL_BUILD"] == "1", "set VERCEL_BUILD=1 to install and run the agent")
        let package = RecordedCLI.fixtures.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let shelf = try Self.folder()
        // A copy, as Craft installs from a clone: `swift test` holds this package's own folder, and the installer's
        // `swift package dump-package` there would wait on it for good.
        let source = try Self.folder().appendingPathComponent("VercelAgent")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        for item in ["Package.swift", "Package.resolved", "Sources", "Tests"] {
            try FileManager.default.copyItem(at: package.appendingPathComponent(item), to: source.appendingPathComponent(item))
        }
        let installation = try await AgentInstaller(folder: shelf).install(.path(source.path))
        XCTAssertEqual(installation.name, "VercelAgent")
        let executable = AgentShelf(folder: shelf).executable(of: installation)

        let entries = try await AgentProcess(executable: executable).describe()
        XCTAssertEqual(entries.map(\.word), ["vercel"])
        XCTAssertEqual(entries[0].phases, [.sourcing, .strategizing, .craft, .test], "where it is available rides its entry")
        XCTAssertEqual(entries[0].requires, [.internet])

        // The runner's own process finds `vercel` on the PATH it is started with: here, the recorded one.
        let tools = try RecordedCLI.install(["whoami", "project", "env-ls-after"])
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = tools.path + ":/usr/bin:/bin"
        let site = try Self.folder().appendingPathComponent("tidewater-site")
        try FileManager.default.createDirectory(at: site.appendingPathComponent(".vercel"), withIntermediateDirectories: true)
        try Data("{\"projectId\":\"prj_91e88231922dbc7d1e61cf65\",\"orgId\":\"team_tidewater\",\"projectName\":\"tidewater-site\"}".utf8)
            .write(to: site.appendingPathComponent(".vercel/project.json"))
        let support = shelf.appendingPathComponent("support")
        let agent = AgentProcess(executable: executable, environment: environment)

        let who = try await agent.perform(word: "vercel", input: Data(#"{"action": "whoami"}"#.utf8), host: AgentHost(directory: site.path, ask: "who am I on Vercel?"))
        XCTAssertEqual(try JSONDecoder().decode(VercelResult.self, from: who).facts.user, "mara")

        // The declared actions ride its entry, and keep their declaration (the installer checked as much before it
        // shelved it). A host that cannot link the package makes it a described one from that entry, as Craft's roster
        // does, and holds each answer again at that package's own door.
        XCTAssertEqual(entries[0].actions?.map(\.name), VercelAction.allCases.map(\.rawValue))
        XCTAssertEqual(entries[0].references?.map(\.name), ["prefixes"])
        XCTAssertEqual(entries[0].output?.fields.map(\.name), AnyAgentPackage(VercelAgent.self).output.fields.map(\.name))
        XCTAssertEqual(AgentActionCheck.problems(entries[0]), [])
        guard case .package(let described) = entries[0].rosterEntry(perform: { input, host in try await agent.perform(word: "vercel", input: input, host: host) }) else {
            return XCTFail("a package's entry describes a package")
        }
        let looked = try JSONDecoder().decode(VercelResult.self, from: try await described.perform(Data(#"{"action": "env"}"#.utf8),
                                                                                                  host: AgentHost(directory: site.path, phase: .sourcing, support: support.path)))
        XCTAssertEqual(looked.facts.envs?.count, 3)
        do {
            _ = try await described.perform(Data(#"{"action": "env-set", "name": "NEXT_PUBLIC_SITE_NAME"}"#.utf8), host: AgentHost(directory: site.path, phase: .craft))
            XCTFail("an `env-set` with no `from` reached the runner")
        } catch {
            XCTAssertEqual(AgentRefusal.of(error), AgentRefusal(.input, ["`env-set` requires `from`: the call left it out"]), "\(error)")
        }

        // The phase a call was made in crosses the wire on the host's offer, and the agent answers for it.
        let planned = try await agent.perform(word: "vercel", input: Data("{}".utf8),
                                              host: AgentHost(directory: site.path, ask: "put the site's variables in order", phase: .strategizing, support: support.path))
        let route = try JSONDecoder().decode(VercelResult.self, from: planned)
        XCTAssertEqual(route.facts.action, "route")
        XCTAssertEqual(route.facts.project, "tidewater-site")
        XCTAssertEqual(route.facts.envs?.map(\.type), ["config", "secret", "config"])
        XCTAssertEqual(route.facts.pushDeploys, true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: support.appendingPathComponent("routes.json").path), "the route is kept in the host's folder for the agent")

        // A refusal crosses the wire as its kind, with its reasons.
        do {
            _ = try await agent.perform(word: "vercel", input: Data(#"{"action": "deploy"}"#.utf8), host: AgentHost(directory: site.path, phase: .strategizing))
            XCTFail("deployed while a plan was written")
        } catch AgentRemoteError.refused(_, let refusal, _) {
            XCTAssertEqual(refusal.kind, .call)
            XCTAssertTrue(refusal.reasons.first?.contains("Put it in the plan as a step") == true, "\(refusal)")
        }
        environment["PATH"] = try Self.folder().path
        do {
            _ = try await AgentProcess(executable: executable, environment: environment).perform(word: "vercel", input: Data("{}".utf8), host: AgentHost(directory: site.path))
            XCTFail("answered with no CLI")
        } catch AgentRemoteError.refused(_, let refusal, _) {
            XCTAssertEqual(refusal.kind, .device)
            XCTAssertTrue(refusal.reasons.first?.contains("npm i -g vercel") == true, "\(refusal)")
        }

        // The sign-in over the wire, on the stand-in CLI: started on its own by the runner, answered with its page,
        // and still waiting once the runner has answered and gone.
        let standin = RecordedCLI.fixtures.deletingLastPathComponent().appendingPathComponent("standin")
        let state = try Self.folder()
        environment["PATH"] = standin.path + ":/usr/bin:/bin"
        environment["STANDIN_STATE"] = state.path
        let signing = AgentProcess(executable: executable, environment: environment)
        let started = try await signing.perform(word: "vercel", input: Data(#"{"action": "login"}"#.utf8),
                                                host: AgentHost(directory: site.path, phase: .sourcing, support: support.path))
        let answer = try XCTUnwrap(try JSONSerialization.jsonObject(with: started) as? [String: Any])
        let signin = try XCTUnwrap((answer["interactions"] as? [[String: Any]])?.first, "\(answer)")
        XCTAssertEqual(signin["kind"] as? String, "signin")
        XCTAssertEqual(signin["url"] as? String, "https://vercel.com/oauth/device?user_code=WDJB-MJHT")
        XCTAssertEqual(signin["code"] as? String, "WDJB-MJHT")
        let kept = try XCTUnwrap(LoginState.read(support.path), "kept in the host's folder for the agent")
        defer { kill(-kept.process.pid, SIGKILL) }
        XCTAssertEqual(kill(kept.process.pid, 0), 0, "the runner has answered and gone; the sign-in still waits for the person")

        // A token the host holds crosses the wire in `perform`, reaches the CLI's environment, and is in no answer.
        let token = "made-up-token-0000-wire"
        try Data(token.utf8).write(to: state.appendingPathComponent("token"))
        let held = try await signing.perform(word: "vercel", input: Data(#"{"action": "login"}"#.utf8),
                                             host: AgentHost(directory: site.path, support: support.path, secrets: ["VERCEL_TOKEN": token]))
        let signed = try JSONDecoder().decode(VercelResult.self, from: held)
        XCTAssertEqual(signed.facts.login, LoginFact(state: "signed-in", via: "token"))
        XCTAssertEqual(signed.facts.user, "mara")
        XCTAssertFalse(String(decoding: held, as: UTF8.self).contains(token))
        XCTAssertFalse(try String(contentsOf: state.appendingPathComponent("argv.log"), encoding: .utf8).contains(token), "never on a command line")
    }

    static func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("vercel-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
