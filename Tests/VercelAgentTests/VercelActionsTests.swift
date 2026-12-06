import Foundation
import GraniteAgents
import XCTest
@testable import VercelAgent
@testable import VercelCore

/// vercel's declaration against its own run: each action as the run does it, the fields and keys as the input and the
/// answer have them, the public prefixes as the rule's own table, and answers held to it at Granite's door.
final class VercelActionsTests: XCTestCase {
    let package = AnyAgentPackage(VercelAgent.self)

    func testEachActionIsDeclaredAsItsRunDoesIt() {
        XCTAssertEqual(AgentActionCheck.problems(of: VercelAgent.self), [])
        XCTAssertEqual(VercelAgent.actions.map(\.name), VercelAction.allCases.map(\.rawValue))
        for (declared, action) in zip(VercelAgent.actions, VercelAction.allCases) {
            let name = action.rawValue
            XCTAssertEqual(declared.effect.changes, action.acts, name)
            XCTAssertEqual(declared.reads, action.reads.map(\.rawValue), name)
            XCTAssertEqual(declared.required, action.required.map(\.key.rawValue), name)
            XCTAssertEqual(declared.makes, action.makes.map(\.rawValue), name)
            XCTAssertEqual(declared.gives, action.gives.map(\.stringValue), name)
            XCTAssertEqual(declared.mayGive, action.mayGive.map(\.stringValue), name)
            XCTAssertEqual(declared.knows, action == .envSet ? ["prefixes"] : [], name)
        }
        let defaults = Dictionary(uniqueKeysWithValues: VercelAgent.actions.filter { !$0.defaultIn.isEmpty }.map { ($0.name, $0.defaultIn) })
        XCTAssertEqual(defaults, ["status": [.sourcing, .craft], "route": [.strategizing], "watch": [.test]], "the run's own `VercelMoment.action`")
        XCTAssertEqual(VercelAgent.actions.filter { $0.effect == .looks }.map(\.name), ["whoami", "status", "route", "watch", "inspect", "logs", "env", "list", "usage", "hosting", "login"],
                       "a sign-in changes no project, so it looks, in every phase")
        XCTAssertEqual(VercelAgent.secrets.map(\.name), ["VERCEL_TOKEN"], "the conventional name a host withholds a pasted token by")
    }

    func testTheFieldsAndKeysAreTheInputsAndTheAnswersOwn() throws {
        // The fields the tables name are the input's, every one of them, and nothing else.
        XCTAssertEqual(VercelField.allCases.map(\.rawValue), package.schema.fields.map(\.name).filter { $0 != AnyAgentPackage.actionField })
        XCTAssertEqual(package.schema.fields.first?.schema, .choice(VercelAction.allCases.map(\.rawValue)), "`action` offers exactly the declared actions")

        // The keys the actions give are the answer's own `CodingKeys`, and `output` is exactly those, as its decoding reads them.
        let own = VercelFacts.CodingKeys.allCases.map(\.stringValue).filter { !AgentAnswerStandard.reserved.contains($0) }
        XCTAssertEqual(Set(VercelAgent.actions.flatMap { $0.gives + $0.mayGive }), Set(own))
        XCTAssertEqual(package.output.fields.map(\.name), own)
        XCTAssertEqual(GraniteSchema.stops(of: VercelResult.self), [], "every key is read to its end")
        XCTAssertTrue(AgentAnswerStandard.reserved.contains(VercelFacts.CodingKeys.action.stringValue), "`action` is the standard's key, said as before")

        // A look makes nothing; an act makes only kinds the package declares, and between them they make every one.
        let kinds = Set(VercelAgent.makes.map(\.kind))
        XCTAssertEqual(Set(VercelAgent.actions.flatMap(\.makes)), kinds)
        XCTAssertTrue(VercelAgent.actions.filter { $0.effect == .looks }.allSatisfy(\.makes.isEmpty))
    }

    func testThePrefixesAreTheRulesOwnTable() throws {
        XCTAssertEqual(VercelAgent.references.map(\.name), ["prefixes"])
        let prefixes = VercelAgent.references[0]
        XCTAssertEqual(prefixes.from, ["name"])
        XCTAssertEqual(prefixes.rows.map(\.key), EnvRule.publicPrefixes)
        for row in prefixes.rows {
            XCTAssertEqual(row.answers, ["envs": .array([.object(["type": .string("config")])])], row.key)
            for target in EnvRule.targets { XCTAssertEqual(EnvRule.type(for: row.key + "SITE_NAME", target: target), .config, "\(row.key) for \(target)") }
        }
    }

    func testTheLineIsTheDeclarations() {
        XCTAssertEqual(AgentActionStatement.line(package), "Actions, by `action` (left out, the phase's default): whoami (looks; gives user, teams, team?); status (looks; default in sourcing, craft; gives user, team?, teams?, project?, route?, linked?, repository?, productionBranch?, branch?, commit?, pushed?, deployment?, deployments?, live?); route (looks; default in strategizing; gives user, teams, needsWord, team?, project?, route?, repository?, productionBranch?, pushDeploys?, branch?, envs?); watch (looks; default in test; gives user, team?, project?, route?, commit?, pushed?, deployment?, live?, log?, waited?); inspect (looks; gives user, deployment, functions, team?, project?, route?); logs (looks; gives user, deployment, log, team?, project?, route?); env (looks; gives user, project, envs, team?, route?); list (looks; gives user, team?, teams?, project?, route?, deployments?, projects?); usage (looks; gives user, usage, team?, teams?, project?, route?); hosting (looks; gives user, hosting, team?, project?, route?); link (acts; gives did, user, team, project, linked, route?); env-set(name, from) (acts; gives did, user, project, envs, team?, route?, deployment?, live?, log?, waited?); redeploy, promote (acts; gives user, did?, team?, project?, route?, deployment?, live?, log?, waited?); retrigger (acts; gives did, user, project, branch, commit, pushed, team?, route?, deployment?, live?, log?, waited?); deploy (acts; gives user, project, did?, team?, route?, deployment?, live?, log?, waited?); rollback(deployment) (acts; gives user, did?, team?, project?, route?, deployment?, live?, log?, waited?); alias(domain, deployment) (acts; gives did, user, team?, project?, route?, deployment?); env-rm(name) (acts; gives did, user, project, envs, team?, route?); setup (acts; gives did?, cli?); login (looks; gives did, login, user?, team?, teams?). Knows prefixes by prefix, read from `name`, setting envs: NEXT_PUBLIC_, VUE_APP_, REACT_APP_, GATSBY_, GRIDSOME_, NUXT_PUBLIC_, STORYBOOK_, VITE_, PUBLIC_, EXPO_PUBLIC_, NG_APP_, REDWOOD_ENV_.")
        let said = AgentActionStatement.said(package, named: "vercel")
        XCTAssertTrue(said.contains("- whoami: looks; reads no field; gives user, teams, team?"), said)
        XCTAssertTrue(said.contains("- env-set: acts; reads project, team, name, targets, from, path, limit, seconds; requires name, from; knows prefixes; makes env, deployment;"), said)
        XCTAssertTrue(said.contains("NEXT_PUBLIC_ sets envs [{\"type\":\"config\"}]"), said)
    }

    // MARK: Through the door

    /// A look and an act, each answered by the real run over a real process (a recorded `vercel` first on the PATH) and
    /// passed through `AnyAgentPackage.perform`, where Granite holds the answer to its declaration.
    func testALookAndAnActThroughTheDoorKeepTheirDeclaration() async throws {
        let site = try site(linked: true)
        try onPath(["whoami", "project", "env-ls-after", "env-rm"])

        let planned = try await package.perform(Data("{}".utf8), host: AgentHost(directory: site.path, phase: .strategizing))
        let route = try unstamped(planned)
        XCTAssertEqual(route["action"], .string("route"), "a bare call while a plan is written does its phase's default")
        XCTAssertEqual(try breaks(route, named: nil, phase: .strategizing, in: site), [])
        for key in VercelAction.route.gives { XCTAssertNotNil(route[key.stringValue], key.stringValue) }

        let removed = try await package.perform(Data(#"{"action": "env-rm", "name": "API_TOKEN"}"#.utf8),
                                                host: AgentHost(directory: site.path, ask: "remove API_TOKEN from Vercel", phase: .craft))
        let act = try unstamped(removed)
        XCTAssertEqual(act["action"], .string("env-rm"))
        XCTAssertEqual(act["did"], .string("removed"))
        XCTAssertEqual(try breaks(act, named: "env-rm", phase: .craft, in: site), [])
        XCTAssertEqual(act["expected"], .array([.object(["kind": .string("env"), "name": .string("API_TOKEN")])]))
    }

    /// Granite refuses a call that names an action and leaves out a field it requires, as `input`, before the run: with
    /// no `vercel` on the PATH, a call that ran would have been refused as `device`.
    func testACallThatLeavesOutAFieldItsActionRequiresIsRefusedBeforeItRuns() async throws {
        let site = try site(linked: true)
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        setenv("PATH", site.path, 1)
        defer { setenv("PATH", path, 1) }
        for (input, problems) in [(#"{"action": "env-set"}"#, ["`env-set` requires `name`: the call left it out", "`env-set` requires `from`: the call left it out"]),
                                  (#"{"action": "alias", "deployment": "dpl_fixed"}"#, ["`alias` requires `domain`: the call left it out"])] {
            do {
                _ = try await package.perform(Data(input.utf8), host: AgentHost(directory: site.path, ask: "point it", phase: .craft))
                XCTFail("\(input) ran")
            } catch {
                XCTAssertEqual(AgentRefusal.of(error), AgentRefusal(.input, problems), "\(error)")
            }
        }
    }

    /// An answer that says another action's keys, or leaves out one it gives, is the package's own bug.
    func testAnAnswerThatBreaksItsDeclarationIsRefused() throws {
        var whoami = VercelOutcome(.whoami)
        whoami.facts.user = "mara"
        whoami.facts.teams = ["tidewater"]
        whoami.facts.envs = []
        var link = VercelOutcome(.link)
        link.facts.user = "mara"
        link.facts.did = "linked"
        link.facts.team = "tidewater"
        link.facts.project = "tidewater-site"
        var login = VercelOutcome(.login)
        login.facts.did = "signed-in"
        login.facts.login = LoginFact(state: "signed-in", via: "cli")
        login.made = [VercelMade(.cli, "vercel")]
        let site = try site(linked: true)
        XCTAssertEqual(try breaks(try object(JSONEncoder().encode(VercelResult(whoami))), named: "whoami", phase: .sourcing, in: site),
                       ["`envs` is not a key `whoami` gives: it gives `user`, `teams`, `team`"])
        XCTAssertEqual(try breaks(try object(JSONEncoder().encode(VercelResult(link))), named: "link", phase: .craft, in: site),
                       ["`link` gives `linked`, and the answer carries none"])
        XCTAssertEqual(try breaks(try object(JSONEncoder().encode(VercelResult(login))), named: "login", phase: .sourcing, in: site),
                       ["`made[0]` is a `cli`, and `login` makes nothing"])
    }

    // MARK: Support

    /// Every way `answer`, to a call that named `named` in `phase`, breaks the answer standard or the action it says it
    /// did; empty when it keeps both.
    func breaks(_ answer: [String: AgentJSON], named: String?, phase: AgentPhase, in site: URL) throws -> [String] {
        AgentAnswerCheck.problems(in: answer, word: package.word, makes: package.makes, directory: site.path, quiet: phase.changes ? nil : phase, secrets: package.secrets)
            + AgentAnswerCheck.actionProblems(in: answer, word: package.word, actions: package.actions, output: package.output,
                                              named: named, phase: phase, phases: package.phases, directory: site.path)
    }

    /// The answer as the check reads it: one JSON object.
    func object(_ data: Data, file: StaticString = #filePath, line: UInt = #line) throws -> [String: AgentJSON] {
        guard case .object(let object)? = AgentJSON(data: data) else {
            XCTFail("not an object: \(String(decoding: data, as: UTF8.self))", file: file, line: line)
            return [:]
        }
        return object
    }

    /// An answer that came through the door, as the package wrote it: without the two keys the runner stamps on it.
    func unstamped(_ data: Data, file: StaticString = #filePath, line: UInt = #line) throws -> [String: AgentJSON] {
        var answer = try object(data, file: file, line: line)
        XCTAssertEqual(answer.removeValue(forKey: "format"), .string(AgentAnswerStandard.format), file: file, line: line)
        XCTAssertEqual(answer.removeValue(forKey: "agent"), .object(["word": .string(package.word)]), file: file, line: line)
        return answer
    }

    /// A made-up site's folder, linked to tidewater/tidewater-site as `vercel link` writes it.
    func site(linked: Bool) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("vercel-actions-\(UUID().uuidString.prefix(8))", isDirectory: true)
        let site = root.appendingPathComponent("tidewater-site")
        try FileManager.default.createDirectory(at: site.appendingPathComponent(".vercel"), withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        if linked {
            try Data("{\"projectId\":\"prj_91e88231922dbc7d1e61cf65\",\"orgId\":\"team_tidewater\",\"projectName\":\"tidewater-site\"}".utf8)
                .write(to: site.appendingPathComponent(".vercel/project.json"))
        }
        return site
    }

    /// The recordings named, as a `vercel` first on the PATH until the test ends.
    func onPath(_ recordings: [String]) throws {
        let tools = try RecordedCLI.install(recordings)
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        setenv("PATH", tools.path + ":/usr/bin:/bin", 1)
        addTeardownBlock {
            setenv("PATH", path, 1)
            try? FileManager.default.removeItem(at: tools)
        }
    }
}
