import XCTest
@testable import VercelCore

/// The moment a call is made in: what a call that names no action does, where nothing may change, and the actions
/// that wait for the person's own words.
final class PhaseTests: XCTestCase {
    /// A linked folder at a pushed head whose deployment is ready and live.
    func settled() -> World {
        let world = World()
        world.link()
        world.git()
        world.runner.recorded("project", "ls", "ls-commit", "env-ls", "inspect-fixed")
        world.live()
        return world
    }

    func testACallWithNoActionDoesItsPhasesWork() async throws {
        for (moment, action) in [(VercelMoment.sourcing, "status"), (.strategizing, "route"), (.craft, "status"), (.test, "watch")] {
            let outcome = try await settled().call(moment: moment)
            XCTAssertEqual(outcome.facts.action, action, "\(moment)")
        }
        let outcome = try await settled().call()
        XCTAssertEqual(outcome.facts.action, "status", "with no phase and no action it says where the site stands")
    }

    func testInAQuestionItSaysWhereTheSiteStands() async throws {
        let outcome = try await settled().call(moment: .sourcing)
        XCTAssertEqual(outcome.facts.project, "tidewater-site")
        XCTAssertEqual(outcome.facts.linked, true)
        XCTAssertEqual(outcome.facts.deployment?.id, "dpl_fixed", "the head commit's deployment")
        XCTAssertEqual(outcome.facts.deployment?.state, "READY")
        XCTAssertEqual(outcome.facts.live?.address, World.live)
        XCTAssertEqual(outcome.facts.live?.status, 200)
    }

    func testWhileAPlanIsWrittenItGivesTheRoute() async throws {
        let outcome = try await settled().call(moment: .strategizing)
        XCTAssertEqual(outcome.facts.team, "tidewater")
        XCTAssertEqual(outcome.facts.project, "tidewater-site")
        XCTAssertEqual(outcome.facts.route, "the folder's own link (.vercel/project.json)")
        XCTAssertEqual(outcome.facts.envs, [EnvFact(name: "NEXT_PUBLIC_API_URL", type: "config", targets: ["production", "preview"], branch: nil)])
        XCTAssertEqual(outcome.facts.pushDeploys, true)
        XCTAssertEqual(outcome.facts.needsWord, ["promote", "rollback", "alias", "env-rm"])
    }

    func testWhileTheWorkIsCheckedItWatchesTheHeadCommit() async throws {
        let world = settled()
        let outcome = try await world.call(moment: .test)
        XCTAssertEqual(outcome.facts.commit, World.fixed)
        XCTAssertEqual(outcome.facts.deployment?.state, "READY")
        XCTAssertEqual(outcome.facts.live?.health?.status, 200)
        XCTAssertEqual(world.http.asked, [World.live, World.live + "/api/health"])
    }

    func testTheActionACallNamesWins() async throws {
        let outcome = try await settled().call(.env, moment: .test)
        XCTAssertEqual(outcome.facts.action, "env")
    }

    func testEveryLookAndTheLoginRunWhereNothingMayChange() {
        for action in VercelAction.allCases where !action.acts {
            XCTAssertFalse(action.needsWords, action.rawValue)
        }
        XCTAssertEqual(VercelAction.allCases.filter(\.acts).map(\.rawValue), ["link", "env-set", "redeploy", "retrigger", "deploy", "promote", "rollback", "alias", "env-rm", "setup"],
                       "installing the CLI is an act")
        XCTAssertEqual(VercelAction.allCases.filter { !$0.acts }.map(\.rawValue), ["whoami", "status", "route", "watch", "inspect", "logs", "env", "list", "usage", "hosting", "login"],
                       "a sign-in changes no project, and a question has no plan to put it in")
    }

    func testAnActingCallWhereNothingMayChangeIsRefusedWithItsPlanStep() async {
        for moment in [VercelMoment.sourcing, .strategizing] {
            for action in VercelAction.allCases where action.acts {
                let world = World()
                let error = await world.refusal(action, moment: moment, ask: "promote it, roll back, remove API_TOKEN, point www.tidewater-site.example") {
                    $0.name = "API_TOKEN"; $0.from = ".env.local"; $0.deployment = "dpl_fixed"; $0.domain = "www.tidewater-site.example"
                }
                guard case .call(let reasons)? = error else { XCTFail("\(action) in \(moment): \(String(describing: error))"); continue }
                XCTAssertEqual(reasons.count, 1)
                XCTAssertTrue(reasons[0].contains("only looks"), reasons[0])
                XCTAssertTrue(reasons[0].contains("Nothing was done"), reasons[0])
                XCTAssertTrue(reasons[0].contains("Put it in the plan as a step"), reasons[0])
                XCTAssertTrue(reasons[0].contains("`vercel` with {\"action\": \"\(action.rawValue)\""), reasons[0])
                XCTAssertTrue(world.runner.commands.isEmpty, "nothing was run, not even whoami")
            }
        }
    }

    func testThePlanStepSaysTheCallAgain() {
        let request = VercelRequest(action: .envSet, name: "NEXT_PUBLIC_API_URL", targets: ["production"], from: ".env.local")
        XCTAssertEqual(PlanStep.text(.envSet, request),
                       "Set NEXT_PUBLIC_API_URL on Vercel for production, redeploy and check the health route: `vercel` with {\"action\": \"env-set\", \"name\": \"NEXT_PUBLIC_API_URL\", \"targets\": [\"production\"], \"from\": \".env.local\"}")
        XCTAssertEqual(PlanStep.text(.deploy, VercelRequest(production: true)),
                       "Deploy this folder to Vercel to production and watch it: `vercel` with {\"action\": \"deploy\", \"production\": true}")
    }

    func testWhileTheWorkIsDoneAnActIsNotHeldBack() async {
        for moment in [VercelMoment.craft, .test] {
            guard case .call(let reasons)? = await World().refusal(.envSet, moment: moment) else { return XCTFail("not a call refusal") }
            XCTAssertFalse(reasons.joined().contains("only looks"), "the fields are what is wrong, not the phase")
            XCTAssertTrue(reasons.contains { $0.contains("needs `name`") }, "\(reasons)")
        }
    }

    // MARK: The person's own words

    func testADestructiveActionWithoutThePersonsWordsIsRefusedAndNothingRuns() async {
        let asks: [String?] = [nil, "Is the last push live yet?", "set the variable and make sure it is live"]
        for action in VercelAction.allCases where action.needsWords {
            for ask in asks {
                let world = World()
                let error = await world.refusal(action, moment: .craft, ask: ask) {
                    $0.name = "API_TOKEN"; $0.deployment = "dpl_fixed"; $0.domain = "www.tidewater-site.example"
                }
                guard case .call(let reasons)? = error else { XCTFail("\(action): \(String(describing: error))"); continue }
                XCTAssertTrue(reasons[0].contains("only on the person's own words"), reasons[0])
                XCTAssertTrue(reasons[0].contains("nothing was done"), reasons[0])
                XCTAssertTrue(world.runner.commands.isEmpty, "nothing was run")
            }
        }
    }

    func testTheWordsThatLetEachOneRun() {
        XCTAssertNil(Words.refusal(for: .promote, ask: "Promote the preview to production.", name: nil, domain: nil))
        XCTAssertNil(Words.refusal(for: .rollback, ask: "that broke it, roll back to yesterday's", name: nil, domain: nil))
        XCTAssertNil(Words.refusal(for: .rollback, ask: "Rollback production", name: nil, domain: nil))
        XCTAssertNil(Words.refusal(for: .alias, ask: "point www.tidewater-site.example at the new deployment", name: nil, domain: "www.tidewater-site.example"))
        XCTAssertNil(Words.refusal(for: .envRm, ask: "remove API_TOKEN from Vercel", name: "API_TOKEN", domain: nil))
        XCTAssertNil(Words.refusal(for: .envRm, ask: "delete the api_token variable", name: "API_TOKEN", domain: nil))
        XCTAssertNotNil(Words.refusal(for: .promote, ask: "roll back", name: nil, domain: nil), "another action's words are not this one's")
        XCTAssertNotNil(Words.refusal(for: .alias, ask: "point the domain at the new deployment", name: nil, domain: "www.tidewater-site.example"), "the ask names the domain")
        XCTAssertNotNil(Words.refusal(for: .envRm, ask: "remove the old variable", name: "API_TOKEN", domain: nil), "the ask names the variable")
        XCTAssertNotNil(Words.refusal(for: .envRm, ask: "set API_TOKEN", name: "API_TOKEN", domain: nil))
        for action in VercelAction.allCases where !action.needsWords {
            XCTAssertNil(Words.refusal(for: action, ask: nil, name: nil, domain: nil), action.rawValue)
        }
    }

    func testAWordSaidAsAThingNotToDoDoesNotAsk() {
        XCTAssertNotNil(Words.refusal(for: .promote, ask: "Do not promote this one.", name: nil, domain: nil))
        XCTAssertNotNil(Words.refusal(for: .promote, ask: "check the preview, don't promote it yet", name: nil, domain: nil))
        XCTAssertNotNil(Words.refusal(for: .rollback, ask: "fix it forward without rolling back", name: nil, domain: nil))
        XCTAssertNotNil(Words.refusal(for: .rollback, ask: "I said not to roll back", name: nil, domain: nil))
        XCTAssertNotNil(Words.refusal(for: .envRm, ask: "never delete API_TOKEN", name: "API_TOKEN", domain: nil))
        XCTAssertNil(Words.refusal(for: .promote, ask: "Don't roll back: promote the preview.", name: nil, domain: nil), "the other one is asked for")
        XCTAssertNil(Words.refusal(for: .rollback, ask: "It is not ready, roll it back", name: nil, domain: nil), "a `not` about something else")
        XCTAssertNil(Words.refusal(for: .envRm, ask: "take API_TOKEN out? yes: get rid of API_TOKEN", name: "API_TOKEN", domain: nil))
    }

    // MARK: Fields

    func testAMissingFieldIsACallRefusalThatSaysWhichAndNothingRuns() async {
        let world = World()
        guard case .call(let reasons)? = await world.refusal(.envSet) else { return XCTFail("not a call refusal") }
        XCTAssertEqual(reasons.count, 2, "both said at once")
        XCTAssertTrue(reasons[0].contains("needs `name`"))
        XCTAssertTrue(reasons[1].contains("needs `from`") && reasons[1].contains("A value never rides a call"), reasons[1])
        XCTAssertTrue(world.runner.commands.isEmpty)
    }

    func testFieldsOutOfRangeAreSaid() {
        XCTAssertTrue(Fields.problems(.envSet, VercelRequest(name: "1BAD", from: "x")).contains { $0.contains("not a variable's name") })
        XCTAssertTrue(Fields.problems(.envSet, VercelRequest(name: "OK", targets: ["staging"], from: "x")).contains { $0.contains("`staging`") })
        XCTAssertTrue(Fields.problems(.list, VercelRequest(limit: 0)).contains { $0.contains("1 to 100") })
        XCTAssertTrue(Fields.problems(.watch, VercelRequest(seconds: 2)).contains { $0.contains("5 to 3600") })
        XCTAssertTrue(Fields.problems(.rollback, VercelRequest(directory: "/x")).contains { $0.contains("needs `deployment`") })
        XCTAssertEqual(Fields.problems(.alias, VercelRequest()).count, 2)
        XCTAssertTrue(Fields.problems(.link, VercelRequest()).contains { $0.contains("came with none") })
        XCTAssertTrue(Fields.problems(.watch, VercelRequest(seconds: 600, directory: "/x")).isEmpty)
    }

    /// The fields an action requires are refused from the one table the agent declares, each in its own words.
    func testEachFieldAnActionRequiresIsRefusedFromItsTable() {
        for action in VercelAction.allCases {
            let said = Fields.problems(action, VercelRequest(directory: "/x")).filter { $0.contains(" needs `") }
            XCTAssertEqual(said, action.required.map { "`\(action.rawValue)` needs `\($0.key.rawValue)`: \($0.value)" }, action.rawValue)
            XCTAssertTrue(action.required.allSatisfy { action.reads.contains($0.key) }, "\(action.rawValue) reads every field it requires")
        }
        XCTAssertEqual(Fields.problems(.envRm, VercelRequest(name: "API_TOKEN", directory: "/x")), [])
    }

    /// The run hands an action only the fields it reads: one it does not read neither steers it nor is refused, and the
    /// plan step it would be says only what it reads.
    func testAnActionIsHandedOnlyTheFieldsItReads() async throws {
        let full = VercelRequest(action: .whoami, project: "p", team: "t", commit: "c", deployment: "d", name: "N", targets: ["preview"], from: "f",
                                 production: true, path: "/h", domain: "example.com", limit: 3, seconds: 9, create: true, directory: "/x", ask: "a",
                                 moment: .craft, support: "/s")
        for action in VercelAction.allCases {
            let read = full.reading(action.reads)
            XCTAssertEqual(VercelField.allCases.filter(read.gives), action.reads, action.rawValue)
            XCTAssertEqual(read.reading(VercelField.allCases), read, "what the host said, and the action, stay: \(action.rawValue)")
            XCTAssertEqual(full.reading([]), VercelRequest(action: .whoami, directory: "/x", ask: "a", moment: .craft, support: "/s"))
        }
        let world = World()
        let who = try await world.call(.whoami) { $0.limit = 500; $0.seconds = 1; $0.targets = ["staging"] }
        XCTAssertEqual(who.facts.user, "mara", "`whoami` reads no field, so none it was given is wrong")
        guard case .call(let reasons)? = await World().refusal(.list, { $0.limit = 500 }) else { return XCTFail("`list` reads `limit`") }
        XCTAssertEqual(reasons, ["`limit` is 500: give 1 to 100."])
        guard case .call(let planned)? = await World().refusal(.link, moment: .strategizing, { $0.project = "tidewater-site"; $0.name = "API_TOKEN"; $0.limit = 3 }) else {
            return XCTFail("an act while a plan is written")
        }
        XCTAssertTrue(planned[0].contains("`vercel` with {\"action\": \"link\", \"project\": \"tidewater-site\"}\""), planned[0])
    }
}
