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
    }

    static func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("vercel-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
