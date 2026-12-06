import Foundation
import GraniteAgents
import XCTest
@testable import VercelAgent
@testable import VercelCore

/// The package as an app finds it: by its record, with the schema a model is shown, the guide a host prompts with,
/// and a call made as a host makes it.
final class VercelAgentTests: XCTestCase {
    nonisolated(unsafe) static var path = ""
    nonisolated(unsafe) static var tools: URL?

    /// A call through the roster starts whatever `vercel` is first on the PATH: here, the recorded one.
    override class func setUp() {
        super.setUp()
        path = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"
        tools = try? RecordedCLI.install(["whoami", "env-ls-after"])
        setenv("PATH", (tools?.path ?? "/made/up") + ":/usr/bin:/bin", 1)
    }

    override class func tearDown() {
        setenv("PATH", path, 1)
        if let tools { try? FileManager.default.removeItem(at: tools) }
        super.tearDown()
    }

    func folder(linked: Bool = false) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vercel-agent-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("site/.vercel"), withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        if linked {
            try Data("{\"projectId\":\"prj_91e88231922dbc7d1e61cf65\",\"orgId\":\"team_tidewater\",\"projectName\":\"tidewater-site\"}".utf8)
                .write(to: folder.appendingPathComponent("site/.vercel/project.json"))
        }
        return folder
    }

    func host(_ folder: URL, ask: String? = nil, phase: AgentPhase? = nil, note: @escaping @Sendable (String) -> Void = { _ in }) -> AgentHost {
        AgentHost(directory: folder.appendingPathComponent("site").path, ask: ask, phase: phase, support: folder.appendingPathComponent("support").path, note: note)
    }

    func testTheRecordIsFoundWithNothingListed() throws {
        let vercel = try XCTUnwrap(GraniteRoster.discovered().package("vercel"), "the record is in this test binary")
        XCTAssertEqual(vercel.module, "VercelAgent")
        XCTAssertEqual(vercel.summary, VercelAgent.summary)
        XCTAssertEqual(vercel.lanes, 2)
        XCTAssertEqual(vercel.makes.map(\.kind), ["link", "deployment", "env", "commit", "alias", "cli", "login"])
        XCTAssertEqual(Set(vercel.makes.map(\.kind)), Set(VercelMade.Kind.allCases.map(\.rawValue)), "every kind the core makes is declared")
    }

    func testTheSchemaIsWhatAModelIsShown() {
        let vercel = AnyAgentPackage(VercelAgent.self)
        XCTAssertEqual(vercel.schema, .object([
            .init(name: "action", schema: .choice(["whoami", "status", "route", "watch", "inspect", "logs", "env", "list", "usage", "hosting",
                                                   "link", "env-set", "redeploy", "retrigger", "deploy", "promote", "rollback", "alias", "env-rm",
                                                   "setup", "login"]), required: false),
            .init(name: "project", schema: .string, required: false),
            .init(name: "team", schema: .string, required: false),
            .init(name: "commit", schema: .string, required: false),
            .init(name: "deployment", schema: .string, required: false),
            .init(name: "name", schema: .string, required: false),
            .init(name: "targets", schema: .array(.string), required: false),
            .init(name: "from", schema: .string, required: false),
            .init(name: "production", schema: .boolean, required: false),
            .init(name: "path", schema: .string, required: false),
            .init(name: "domain", schema: .string, required: false),
            .init(name: "limit", schema: .integer, required: false),
            .init(name: "seconds", schema: .integer, required: false),
            .init(name: "create", schema: .boolean, required: false),
        ]))
        XCTAssertFalse(vercel.takesDirectory, "the folder is the host's to say, beside the call")
        XCTAssertEqual(Set(vercel.fields.keys), ["action", "project", "team", "commit", "deployment", "name", "targets", "from", "production", "path", "domain",
                                                 "limit", "seconds", "create"], "a note beside every field the model sees")
        for action in VercelAction.allCases {
            XCTAssertTrue(vercel.fields["action"]!.contains("`\(action.rawValue)`"), "the note names \(action.rawValue)")
        }
        XCTAssertNil(vercel.fields["value"], "there is no field a value could ride")
    }

    func testItSaysWhereItIsAvailableAndWhatItNeeds() {
        let vercel = AnyAgentPackage(VercelAgent.self)
        XCTAssertEqual(vercel.phases, [.sourcing, .strategizing, .craft, .test])
        XCTAssertEqual(vercel.requires, [.internet])
        XCTAssertEqual(vercel.keeps, "its routes: which team and project each folder's calls went to, so a folder routed once is not asked about again; and while a sign-in it started waits for you, that sign-in's page, code and the CLI's output, gone once you are signed in. Names only, never a token, on this Mac only")
        XCTAssertEqual(vercel.secrets, [AgentSecret(name: "VERCEL_TOKEN", why: VercelAgent.token.why, url: "https://vercel.com/account/tokens")],
                       "the one secret it may ask the host for, by the name the CLI reads")
        XCTAssertEqual(Set(VercelMoment.allCases.map(\.rawValue)), Set(AgentPhase.allCases.map(\.rawValue)), "the core's moments are Granite's phases, by name")
        XCTAssertEqual(VercelMoment.allCases.filter(\.quiet).map(\.rawValue), AgentPhase.allCases.filter { !$0.changes }.map(\.rawValue),
                       "where the core only looks is where Granite says nothing changes")
        XCTAssertEqual(vercel.makes.first?.into, [".vercel/*", ".gitignore"], "the only files it writes in a project are a link's")
        XCTAssertTrue(vercel.makes.dropFirst().allSatisfy { $0.into.isEmpty }, "everything else is made on Vercel")
    }

    func testTheGuideSaysHowToUseIt() {
        let guide = AnyAgentPackage(VercelAgent.self).guide
        for words in ["available in every phase", "a call that names no `action` does what its phase needs", "going live is a push",
                      "`{\"action\": \"watch\"}`", "`deployment.state`", "`live.status`", "`live.health`", "answers 500 is not live",
                      "Asked whether a push already made is live, `status`", "still building is not live yet, and saying so is the answer",
                      "`whoami`", "`status`", "`route`", "`inspect`", "`logs`", "`env`", "`list`", "`usage`", "`hosting`",
                      "`link`", "`env-set`", "`redeploy`", "`retrigger`", "`deploy`", "`create: true`", "`production: true`",
                      "puts `.env.local` and `.gitignore` back as they were", "it only looks", "refused with the plan step that would do it",
                      "A value never rides a call", "`from`", "never ask the person to paste one", "never write one in a field",
                      "You do not choose a variable's type", "never as a secret",
                      "`promote`, `rollback`, `alias`", "`env-rm` run only when the person's own request asks for it",
                      "ask the person, never guess", "`npx --yes vercel@latest`", "`VERCEL_TOKEN`, which reaches the CLI unseen",
                      "never ask the person to paste a token or a password into the chat", "It sets the CLI up and signs it in itself",
                      "`setup` installs the CLI with npm while the work is under way", "`login`, in any phase",
                      "answers at once with the page the person opens to approve it", "then call again", "asks the person for a token by its name",
                      "(and signs in, with `login`)", "`reach` when nobody is signed in (call `login`)", "`device` when there is no CLI (call `setup`",
                      "`vercel login`", "`reach`", "`device`", "`call` is yours to correct", "`expected`", "`made`", "`problems`",
                      "never call live what `problems` says is not"] {
            XCTAssertTrue(guide.contains(words), "the guide says \(words)")
        }
        XCTAssertFalse(guide.contains("\n"), "one paragraph, as a host's prompt carries it")
        XCTAssertFalse(VercelAgent.summary.contains("\n"))
    }

    /// The call as a host makes it: JSON in, the folder and the person's ask beside it, JSON out.
    func testACallThroughTheRosterAnswersOverARealProcess() async throws {
        let folder = try folder()
        let answer = try await AnyAgentPackage(VercelAgent.self).perform(Data(#"{"action": "whoami"}"#.utf8), host: host(folder, ask: "who am I on Vercel?"))
        let result = try JSONDecoder().decode(VercelResult.self, from: answer)
        XCTAssertEqual(result.facts.action, "whoami")
        XCTAssertEqual(result.facts.user, "mara")
        XCTAssertEqual(result.facts.teams, ["tidewater", "quill-press"])
        XCTAssertEqual(result.paths, [])
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: answer) as? [String: Any])
        XCTAssertEqual(object["format"] as? String, AgentAnswerStandard.format, "granite-answer/1, stamped by the runner")
        XCTAssertEqual((object["agent"] as? [String: Any])?["word"] as? String, "vercel")
        XCTAssertEqual(object["user"] as? String, "mara", "its own keys sit flat beside the standard's")
        for key in ["paths", "notes", "made", "expected", "problems", "action"] { XCTAssertNotNil(object[key], key) }
        XCTAssertNil(object["facts"], "no wrapper")
    }

    /// The moment rides the host's offer, never the call: the same empty input is answered for the phase it came in.
    func testAnEmptyCallIsAnsweredForThePhaseItWasMadeIn() async throws {
        let folder = try folder(linked: true)
        func call(_ phase: AgentPhase?, _ input: String = "{}") async throws -> VercelResult {
            try JSONDecoder().decode(VercelResult.self, from: try await AnyAgentPackage(VercelAgent.self).perform(Data(input.utf8), host: host(folder, phase: phase)))
        }
        let named = try await call(.sourcing, #"{"action": "env"}"#)
        XCTAssertEqual(named.facts.action, "env")
        XCTAssertEqual(named.facts.team, "tidewater")
        XCTAssertEqual(named.facts.envs?.map(\.name), ["NEXT_PUBLIC_API_URL", "API_TOKEN", "NEXT_PUBLIC_SITE_NAME"])
        XCTAssertEqual(named.facts.route, "the folder's own link (.vercel/project.json)")
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("support/routes.json").path), "its route is kept in the folder the host keeps for it")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("site").path), [".vercel"], "and nothing is written into the project")

        // No recording answers the project's record, so each default action is known by what it asked for and was refused.
        for (phase, asked) in [(AgentPhase.sourcing, "vercel api /v9/projects/tidewater-site --raw"), (.strategizing, "vercel api /v9/projects/tidewater-site --raw"),
                               (.test, "give `commit` or `deployment`")] {
            do {
                let result = try await call(phase)
                XCTFail("\(phase) answered \(result.facts.action)")
            } catch {
                XCTAssertTrue("\(AgentRefusal.of(error)?.reasons ?? [])".contains(asked), "\(phase): \(error)")
            }
        }
    }

    func testWhereNothingMayChangeAnActingCallIsRefusedAsACallWithItsPlanStep() async throws {
        let folder = try folder(linked: true)
        for phase in [AgentPhase.sourcing, .strategizing] {
            do {
                _ = try await AnyAgentPackage(VercelAgent.self).perform(Data(#"{"action": "deploy"}"#.utf8), host: host(folder, phase: phase))
                XCTFail("deployed in \(phase)")
            } catch {
                let refusal = try XCTUnwrap(AgentRefusal.of(error), "\(error)")
                XCTAssertEqual(refusal.kind, .call)
                XCTAssertTrue(refusal.reasons[0].contains("Put it in the plan as a step: \"Deploy this folder to Vercel as a preview and watch it: `vercel` with {\"action\": \"deploy\"}\""), refusal.reasons[0])
            }
        }
    }

    func testADestructiveActionNeedsThePersonsWordsFromTheHost() async throws {
        let folder = try folder(linked: true)
        let input = Data(#"{"action": "env-rm", "name": "API_TOKEN"}"#.utf8)
        for ask in [nil, "set the variables up"] as [String?] {
            do {
                _ = try await AnyAgentPackage(VercelAgent.self).perform(input, host: host(folder, ask: ask, phase: .craft))
                XCTFail("removed without being asked")
            } catch {
                XCTAssertEqual(AgentRefusal.of(error)?.kind, .call, "\(error)")
                XCTAssertTrue("\(error)".contains("only on the person's own words"), "\(error)")
            }
        }
    }

    func testRefusalsAreCountedByWhoseTheyAreToFix() async throws {
        XCTAssertEqual(VercelError.device(VercelCLI.install).refusal.kind, .device)
        XCTAssertEqual(VercelError.reach("Not signed in").refusal.kind, .reach)
        XCTAssertEqual(VercelError.call(["a", "b"]).refusal, AgentRefusal(.call, ["a", "b"]))
        do {
            _ = try await AnyAgentPackage(VercelAgent.self).perform(Data(#"{"action": "launch"}"#.utf8), host: AgentHost())
            XCTFail("`launch` is no action")
        } catch {
            XCTAssertEqual(AgentRefusal.of(error)?.kind, .input, "\(error)")
        }
    }

    // MARK: The answer

    func testAnActingAnswerKeepsTheStandard() throws {
        let folder = try folder(linked: true)
        var link = VercelOutcome(.link)
        link.paths = [".vercel/project.json"]
        link.expected = [VercelExpected(.link, "tidewater/tidewater-site")]
        link.made = [VercelMade(.link, "tidewater/tidewater-site", path: ".vercel/project.json", state: .written)]
        var set = VercelOutcome(.envSet)
        set.expected = [VercelExpected(.env, "API_TOKEN"), VercelExpected(.deployment, "production")]
        set.made = [VercelMade(.env, "API_TOKEN"), VercelMade(.deployment, "production")]
        set.problems = [VercelProblem("read-back", "x")]
        var removed = VercelOutcome(.envRm)
        removed.made = [VercelMade(.env, "API_TOKEN", state: .removed)]
        for outcome in [link, set, removed] {
            let data = try JSONEncoder().encode(VercelResult(outcome))
            guard case .object(let answer)? = AgentJSON(data: data) else { return XCTFail("not an object") }
            XCTAssertEqual(AgentAnswerCheck.problems(in: answer, word: "vercel", makes: VercelAgent.makes, directory: folder.appendingPathComponent("site").path), [],
                           outcome.facts.action)
        }
        XCTAssertEqual(VercelResult(set).made, [AgentMade(kind: "env", name: "API_TOKEN", state: .unchanged), AgentMade(kind: "deployment", name: "production", state: .unchanged)],
                       "a thing made on Vercel has no file: the standard's word for no file changed")
        XCTAssertEqual(VercelResult(link).made, [AgentMade(kind: "link", name: "tidewater/tidewater-site", path: ".vercel/project.json", state: .written)])
        XCTAssertEqual(VercelResult(removed).made.first?.state, .removed)
    }

    func testALookWritesNoPathSoItKeepsThePromiseOfAQuietPhase() throws {
        var status = VercelOutcome(.status)
        status.notes = ["x"]
        let data = try JSONEncoder().encode(VercelResult(status))
        guard case .object(let answer)? = AgentJSON(data: data) else { return XCTFail("not an object") }
        XCTAssertEqual(AgentAnswerCheck.problems(in: answer, word: "vercel", makes: VercelAgent.makes, directory: "/tmp", quiet: .sourcing), [])
    }

    func testTheAnswerIsOneFlatObjectAndReadsBackTheSame() throws {
        var outcome = VercelOutcome(.watch)
        outcome.facts.deployment = DeploymentFact(id: "dpl_fixed", url: "https://tidewater-site-fixed-tidewater.vercel.app", state: "READY", target: "production")
        outcome.facts.live = LiveFact(address: "https://tidewater-site.vercel.app", status: 200, health: HealthFact(path: "/api/health", status: 200, says: "{\"ok\": true}"))
        outcome.notes = ["dpl_fixed is ready."]
        outcome.problems = [VercelProblem("health", "x")]
        let result = VercelResult(outcome)
        let data = try JSONEncoder().encode(result)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["action", "deployment", "live", "paths", "notes", "made", "expected", "problems"], "only what the action found is said")
        XCTAssertEqual(try JSONDecoder().decode(VercelResult.self, from: data), result)
    }

    // MARK: Setup and sign-in

    func testASignInAndATokenAskedForKeepTheStandardInAQuietPhase() throws {
        var started = VercelOutcome(.login)
        started.interactions = [.signin(url: "https://vercel.com/oauth/device?user_code=WDJB-MJHT", code: "WDJB-MJHT")]
        var asked = VercelOutcome(.login)
        asked.expected = [VercelExpected(.login, "vercel")]
        asked.interactions = [.token]
        asked.problems = [VercelProblem("login", "x")]
        var installed = VercelOutcome(.setup)
        installed.expected = [VercelExpected(.cli, "vercel")]
        installed.made = [VercelMade(.cli, "vercel")]
        for outcome in [started, asked, installed] {
            let data = try JSONEncoder().encode(VercelResult(outcome))
            guard case .object(let answer)? = AgentJSON(data: data) else { return XCTFail("not an object") }
            XCTAssertEqual(AgentAnswerCheck.problems(in: answer, word: "vercel", makes: VercelAgent.makes, directory: "/tmp", quiet: .sourcing,
                                                     secrets: VercelAgent.secrets), [], outcome.facts.action)
        }
        XCTAssertEqual(VercelResult(started).interactions, [.signin(url: "https://vercel.com/oauth/device?user_code=WDJB-MJHT", code: "WDJB-MJHT", title: "Sign in to Vercel")])
        let secret = try XCTUnwrap(VercelResult(asked).interactions.first)
        XCTAssertEqual(secret, .secret(VercelAgent.token, title: "Vercel token"))
        XCTAssertEqual(secret.name, "VERCEL_TOKEN")
        XCTAssertEqual(secret.url, "https://vercel.com/account/tokens")
        let keys = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(secret)) as? [String: Any]).keys
        XCTAssertTrue(Set(keys).isSubset(of: AgentInteraction.secretKeys), "a secret is asked for by name and never held: \(keys)")

        // A host that has not been told of the secret refuses the answer: the declaration is what lets it through.
        guard case .object(let answer)? = AgentJSON(data: try JSONEncoder().encode(VercelResult(asked))) else { return XCTFail("not an object") }
        XCTAssertFalse(AgentAnswerCheck.problems(in: answer, word: "vercel", makes: VercelAgent.makes, directory: "/tmp").isEmpty)
        XCTAssertNil((try JSONSerialization.jsonObject(with: JSONEncoder().encode(VercelResult(VercelOutcome(.whoami)))) as? [String: Any])?["interactions"],
                     "an answer that asks nothing says nothing of it")
    }

    /// The token rides the host's offer, reaches the CLI's environment, and is said nowhere: not in the call, not in
    /// the answer, not when the CLI says it back.
    func testATokenTheHostHoldsReachesTheCLIAndNeverTheAnswer() async throws {
        let folder = try folder(linked: true)
        let state = folder.appendingPathComponent("standin")
        try FileManager.default.createDirectory(at: state, withIntermediateDirectories: true)
        let token = "made-up-token-0000-roster"
        try Data(token.utf8).write(to: state.appendingPathComponent("token"))
        let standin = RecordedCLI.fixtures.deletingLastPathComponent().appendingPathComponent("standin")
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        setenv("PATH", standin.path + ":/usr/bin:/bin", 1)
        setenv("STANDIN_STATE", state.path, 1)
        setenv("STANDIN_ECHO", "1", 1)
        defer { setenv("PATH", path, 1); unsetenv("STANDIN_STATE"); unsetenv("STANDIN_ECHO") }
        let host = AgentHost(directory: folder.appendingPathComponent("site").path, phase: .sourcing, support: folder.appendingPathComponent("support").path,
                             secrets: ["VERCEL_TOKEN": token, "SOMETHING_ELSE": "made-up-other-value"])
        let vercel = AnyAgentPackage(VercelAgent.self)
        let answer = try await vercel.perform(Data(#"{"action": "login"}"#.utf8), host: host)
        let result = try JSONDecoder().decode(VercelResult.self, from: answer)
        XCTAssertEqual(result.facts.login, LoginFact(state: "signed-in", via: "token"))
        XCTAssertEqual(result.facts.user, "mara", "the stand-in signed in on the token in its environment")
        XCTAssertFalse(String(decoding: answer, as: UTF8.self).contains(token))
        do {
            _ = try await vercel.perform(Data(#"{"action": "env"}"#.utf8), host: host)
            XCTFail("the stand-in answers no env")
        } catch {
            let refusal = try XCTUnwrap(AgentRefusal.of(error), "\(error)")
            XCTAssertTrue(refusal.reasons.joined().contains("[secret VERCEL_TOKEN]"), "said back by the CLI, and withheld: \(refusal.reasons)")
            XCTAssertFalse("\(error)".contains(token))
        }
        let argv = try String(contentsOf: state.appendingPathComponent("argv.log"), encoding: .utf8)
        XCTAssertFalse(argv.contains(token), "never a word of a command: \(argv)")
    }

    func testABigAnswerIsFittedNotCut() throws {
        var outcome = VercelOutcome(.logs)
        outcome.facts.log = (1...2000).map { "line \($0): " + String(repeating: "a build said something long. ", count: 4) }
        outcome.facts.deployments = (1...40).map { DeploymentFact(id: "dpl_\($0)", state: "READY") }
        let result = VercelResult(outcome).fitted()
        XCTAssertLessThanOrEqual(result.size, VercelResult.limit)
        XCTAssertEqual(result.facts.log?.last, outcome.facts.log?.last, "a log keeps its end")
        XCTAssertEqual(result.facts.deployments?.first?.id, "dpl_1", "a list keeps its newest")
        XCTAssertEqual(result.problems.last?.kind, "trim")
        XCTAssertTrue(result.problems.last!.text.contains("`log`"), result.problems.last!.text)
        XCTAssertEqual(VercelResult(VercelOutcome(.whoami)).fitted().problems, [], "a small answer is as it was")
    }
}
