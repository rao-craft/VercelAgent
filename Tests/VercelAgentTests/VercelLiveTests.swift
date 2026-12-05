import Foundation
import GraniteAgents
import XCTest
@testable import VercelAgent
@testable import VercelCore

/// The real agent against the real Vercel, as whoever is signed in to the CLI on this Mac. Gated: `VERCEL_LIVE=1`.
///
/// PIN: IT MAKES SOMETHING REAL, PUBLIC, AND LEAVES IT. One new project, `craft-parity-<stamp>`, with one production
/// deployment of one file (a new project's first deployment is production: its address answers anyone), in the signed-in person's team (`VERCEL_LIVE_TEAM` says which when there are several). Nothing is deleted:
/// the run prints the project's name and the command that removes it, for the person to run.
/// It is skipped, and says why, when nobody is signed in or the stored login is no longer valid.
final class VercelLiveTests: XCTestCase {
    func testASignedInPersonCanLinkDeployWatchAndInspect() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["VERCEL_LIVE"] == "1",
                          "set VERCEL_LIVE=1 to run against the real Vercel: it makes one project named craft-parity-<stamp> and leaves it")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("vercel-live-\(UUID().uuidString.prefix(8))", isDirectory: true)
        let site = root.appendingPathComponent("site"), support = root.appendingPathComponent("support")
        try FileManager.default.createDirectory(at: site, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        func call(_ input: [String: Any], ask: String? = nil, phase: AgentPhase? = nil) async throws -> VercelResult {
            let host = AgentHost(directory: site.path, ask: ask, phase: phase, support: support.path, note: { print("  " + $0) })
            let answer = try await AnyAgentPackage(VercelAgent.self).perform(try JSONSerialization.data(withJSONObject: input), host: host)
            return try JSONDecoder().decode(VercelResult.self, from: answer)
        }

        // Who is signed in: nothing of the login is read or printed, only what `whoami` says.
        let who: VercelResult
        do {
            who = try await call(["action": "whoami"])
        } catch {
            if let refusal = AgentRefusal.of(error), [.reach, .device].contains(refusal.kind) {
                throw XCTSkip("the live run was skipped: \(refusal.reasons.joined(separator: " "))")
            }
            throw error
        }
        let user = try XCTUnwrap(who.facts.user)
        let teams = who.facts.teams ?? []
        let asked = ProcessInfo.processInfo.environment["VERCEL_LIVE_TEAM"]
        guard let team = asked ?? who.facts.team ?? (teams.count == 1 ? teams.first : nil) else {
            throw XCTSkip("the live run was skipped: \(user) is in \(teams.count) teams (\(teams.joined(separator: ", "))) and the CLI names none; set VERCEL_LIVE_TEAM to one of them")
        }
        print("signed in to Vercel as \(user); the project goes to the team \(team)")

        let stamp = { () -> String in
            let format = DateFormatter()
            format.dateFormat = "yyyyMMdd-HHmmss"
            format.timeZone = TimeZone(identifier: "UTC")
            return format.string(from: Date())
        }()
        let project = "craft-parity-\(stamp)"
        try Data("<!doctype html><title>craft parity</title><p>A one-file preview made by VercelAgent's live test (\(stamp)). It can be deleted.</p>\n".utf8)
            .write(to: site.appendingPathComponent("index.html"))
        // Said whatever happens next: the project is asked for in the next call, and nothing here deletes it.
        defer { print("this run asked Vercel for the project \(project) in the team \(team); when it is there, remove it with: vercel project rm \(project) --scope \(team)") }

        // A new project, linked: the folder gets the link and nothing beside it.
        let linked = try await call(["action": "link", "project": project, "team": team, "create": true], phase: .craft)
        XCTAssertEqual(linked.made.map(\.name), ["\(team)/\(project)"])
        XCTAssertEqual(linked.problems, [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: site.appendingPathComponent(".env.local").path), "the token line linking writes is put back")
        XCTAssertEqual(try String(contentsOf: site.appendingPathComponent(".gitignore"), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines), ".vercel")

        // A new project's first deployment is production whatever the CLI is told, so a preview of it is refused
        // before anything is sent, and the first deployment is made by a call that says so.
        do {
            _ = try await call(["action": "deploy"], phase: .craft)
            XCTFail("a preview of a project with no deployment was sent")
        } catch {
            XCTAssertEqual(AgentRefusal.of(error)?.kind, .call)
        }
        let deployed = try await call(["action": "deploy", "production": true], phase: .craft)
        print("deployed: \(deployed.facts.deployment?.id ?? "?") (\(deployed.facts.deployment?.target ?? "?")), \(deployed.facts.deployment?.state ?? "?"), \(deployed.facts.live?.address ?? "no address")")
        for problem in deployed.problems { print("  problem (\(problem.kind)): \(problem.text)") }
        XCTAssertEqual(deployed.facts.deployment?.state, "READY")
        XCTAssertEqual(deployed.facts.deployment?.target, "production")
        XCTAssertEqual(deployed.made.count, 1)
        XCTAssertTrue(deployed.problems.allSatisfy { ["live", "health"].contains($0.kind) }, "\(deployed.problems)")
        let id = try XCTUnwrap(deployed.facts.deployment?.id)

        let watched = try await call(["action": "watch", "deployment": id], phase: .test)
        XCTAssertEqual(watched.facts.deployment?.state, "READY")
        XCTAssertNotNil(watched.facts.live?.address)
        print("live: \(watched.facts.live?.address ?? "?") answers \(watched.facts.live?.status.map(String.init) ?? "nothing")")

        let inspected = try await call(["action": "inspect", "deployment": id])
        XCTAssertEqual(inspected.facts.deployment?.id, id)
        XCTAssertEqual(inspected.facts.deployment?.state, "READY")

        let stands = try await call([:], ask: "Is it live?", phase: .sourcing)
        XCTAssertEqual(stands.facts.project, project)
        XCTAssertEqual(stands.facts.linked, true)
    }
}
