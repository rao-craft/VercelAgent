import XCTest
@testable import VercelCore

/// The watch, on a clock that jumps: a commit's deployment followed to its end, then asked from outside.
final class WatchTests: XCTestCase {
    func world(head: String = World.fixed, pushed: Bool = true) -> World {
        let world = World()
        world.link()
        world.git(head: head, pushed: pushed)
        return world
    }

    static let building = World.recorded("inspect-building", "dpl_first", as: "dpl_fixed")

    func testItWatchesUntilReadyThenAsksTheLiveAddressAndItsHealthRoute() async throws {
        let world = world()
        world.runner.recorded("ls-commit")
        world.runner.on("vercel inspect dpl_fixed --json", Self.building, Self.building, Recorded.result("inspect-fixed"))
        world.live()
        let outcome = try await world.call(.watch)
        XCTAssertEqual(world.clock.sleeps, [5, 5], "two looks at a build, five seconds apart, on the clock handed in")
        XCTAssertEqual(outcome.facts.waited, 10)
        XCTAssertEqual(outcome.facts.commit, World.fixed)
        XCTAssertEqual(outcome.facts.deployment?.id, "dpl_fixed")
        XCTAssertEqual(outcome.facts.deployment?.state, "READY")
        XCTAssertEqual(outcome.facts.deployment?.commit, World.fixed)
        XCTAssertEqual(outcome.facts.deployment?.branch, "main")
        XCTAssertEqual(outcome.facts.live?.address, World.live, "production is asked at its first alias")
        XCTAssertEqual(outcome.facts.live?.status, 200)
        XCTAssertEqual(outcome.facts.live?.health?.path, "/api/health")
        XCTAssertEqual(outcome.facts.live?.health?.status, 200)
        XCTAssertTrue(outcome.facts.live!.health!.says!.contains("\"ok\": true"), outcome.facts.live!.health!.says!)
        XCTAssertEqual(world.http.asked, [World.live, World.live + "/api/health"])
        XCTAssertTrue(outcome.problems.isEmpty, "\(outcome.problems)")
        XCTAssertEqual(world.notes.all, ["vercel: dpl_fixed is building", "vercel: dpl_fixed is ready"])
        XCTAssertTrue(world.runner.unanswered.isEmpty, "\(world.runner.unanswered)")
        XCTAssertTrue(outcome.made.isEmpty && outcome.paths.isEmpty, "a watch changes nothing")
    }

    func testAFailedBuildAnswersWithTheEndOfItsLog() async throws {
        let world = world(head: World.broken)
        world.runner.on(World.listed(World.broken), World.listing(commit: World.broken))
        world.runner.recorded("inspect-broken", "inspect-broken-logs")
        let outcome = try await world.call(.watch)
        XCTAssertEqual(outcome.facts.deployment?.state, "ERROR")
        XCTAssertEqual(outcome.problems.map(\.kind), ["failed"])
        XCTAssertTrue(outcome.problems[0].text.contains("The build of dpl_broken failed: Error: Command \"npm run build\" exited with 1"), outcome.problems[0].text)
        XCTAssertTrue(outcome.problems[0].text.contains("`redeploy`"), "the fix for a failure that was not the code's")
        XCTAssertEqual(outcome.facts.log?.last, "Error: Command \"npm run build\" exited with 1")
        XCTAssertTrue(outcome.facts.log!.contains("Error: Unexpected token `{{` in public/index.html (12:4)"))
        XCTAssertNil(outcome.facts.live)
        XCTAssertTrue(world.http.asked.isEmpty, "a failed build has no address to ask")
        XCTAssertTrue(world.clock.sleeps.isEmpty)
    }

    func testABuildThatOutlastsTheLimitIsATimeoutNotAWait() async throws {
        let world = world()
        world.runner.recorded("ls-commit")
        world.runner.on("vercel inspect dpl_fixed --json", Self.building)
        let outcome = try await world.call(.watch) { $0.seconds = 20 }
        XCTAssertEqual(world.clock.sleeps, [5, 5, 5, 5])
        XCTAssertEqual(outcome.facts.waited, 20)
        XCTAssertEqual(outcome.facts.deployment?.state, "BUILDING")
        XCTAssertEqual(outcome.problems.map(\.kind), ["timeout"])
        XCTAssertTrue(outcome.problems[0].text.contains("still building after 20 seconds") && outcome.problems[0].text.contains("`seconds`"), outcome.problems[0].text)
        XCTAssertTrue(world.http.asked.isEmpty)
    }

    /// PIN: a watch made while a question gathers its answer says where the deployment stands at once (2026-12-06,
    /// parity G77): a deployment still building is the answer to "is it live yet?", and waiting for it is a build's
    /// work. The call's `seconds` do not make it wait there; the person's own words do.
    func testWhileAQuestionGathersAWatchSaysWhereItStandsAtOnce() async throws {
        let world = world()
        world.runner.recorded("ls-commit")
        world.runner.on("vercel inspect dpl_fixed --json", Self.building)
        let outcome = try await world.call(.watch, moment: .sourcing, ask: "Is the last push live yet?") { $0.seconds = 300 }
        XCTAssertTrue(world.clock.sleeps.isEmpty, "no wait: \(world.clock.sleeps)")
        XCTAssertEqual(outcome.facts.deployment?.state, "BUILDING")
        XCTAssertEqual(outcome.facts.waited, 0)
        XCTAssertTrue(outcome.problems.isEmpty, "where it stands is the answer, not a timeout: \(outcome.problems)")
        let said = outcome.notes.joined(separator: "\n")
        XCTAssertTrue(said.contains("dpl_fixed is building, so it is not live yet"), said)
        XCTAssertTrue(said.contains("waiting for it to finish is a build's work"), said)
        XCTAssertTrue(world.http.asked.isEmpty)
    }

    /// Asked to be told once it is live, a question's watch waits as a build's does; told not to wait, it does not.
    func testAPersonWhoAsksToBeToldOnceItIsLiveIsWaitedFor() async throws {
        let world = world()
        world.runner.recorded("ls-commit")
        world.runner.on("vercel inspect dpl_fixed --json", Self.building, Self.building, Recorded.result("inspect-fixed"))
        world.live()
        let outcome = try await world.call(.watch, moment: .sourcing, ask: "Let me know when the last push is live.")
        XCTAssertEqual(world.clock.sleeps, [5, 5])
        XCTAssertEqual(outcome.facts.deployment?.state, "READY")
        for ask in ["Is it live yet? Don't wait for it.", "is the site live"] {
            XCTAssertFalse(Words.asksToWait(ask), ask)
        }
        for ask in ["Wait until it is live and tell me", "watch the deploy", "tell me once it's up"] {
            XCTAssertTrue(Words.asksToWait(ask), ask)
        }
    }

    /// In a question, a push that has not become a deployment yet is said at once too; in the work it is waited for.
    func testWhileAQuestionGathersAPushWithNoDeploymentYetIsSaidAtOnce() async throws {
        let head = String(repeating: "9", count: 40)
        let world = world(head: head)
        world.runner.recorded("ls-none")
        let outcome = try await world.call(.watch, moment: .sourcing, ask: "Is the last push live yet?")
        XCTAssertTrue(world.clock.sleeps.isEmpty)
        XCTAssertTrue(outcome.problems.isEmpty, "\(outcome.problems)")
        XCTAssertTrue(outcome.notes.joined().contains("No deployment of 9999999 is there yet"), outcome.notes.joined())
    }

    func testTheLimitIsTenMinutesWhenTheCallGivesNone() async throws {
        let world = world()
        world.runner.recorded("ls-commit")
        world.runner.on("vercel inspect dpl_fixed --json", Self.building)
        let outcome = try await world.call(.watch)
        XCTAssertEqual(world.clock.waited, 600)
        XCTAssertEqual(outcome.problems.map(\.kind), ["timeout"])
    }

    func testACommitThatIsNotPushedIsSaidAtOnce() async throws {
        let head = String(repeating: "9", count: 40)
        let world = world(head: head, pushed: false)
        world.runner.recorded("ls-none")
        let outcome = try await world.call(.watch)
        XCTAssertEqual(outcome.problems.map(\.kind), ["not-pushed"])
        XCTAssertTrue(outcome.problems[0].text.contains("Commit 9999999 is on no remote branch") && outcome.problems[0].text.contains("push it"), outcome.problems[0].text)
        XCTAssertEqual(outcome.facts.pushed, false)
        XCTAssertNil(outcome.facts.deployment)
        XCTAssertTrue(world.clock.sleeps.isEmpty, "nothing is waited for")
    }

    func testAPushThatMadeNoDeploymentIsSaidAfterNinetySecondsAndNamesRetrigger() async throws {
        let head = String(repeating: "9", count: 40)
        let world = world(head: head)
        world.runner.recorded("ls-none")
        let outcome = try await world.call(.watch)
        XCTAssertEqual(world.clock.waited, 90)
        XCTAssertEqual(outcome.problems.map(\.kind), ["no-deployment"])
        XCTAssertTrue(outcome.problems[0].text.contains("No deployment came for 9999999 in 90 seconds") && outcome.problems[0].text.contains("`retrigger`"), outcome.problems[0].text)
    }

    func testADeploymentThatAppearsAMomentAfterThePushIsFound() async throws {
        let world = world()
        world.runner.on(World.listed(World.fixed), Recorded.result("ls-none"), Recorded.result("ls-none"), Recorded.result("ls-commit"))
        world.runner.recorded("inspect-fixed")
        world.live()
        let outcome = try await world.call(.watch)
        XCTAssertEqual(outcome.facts.deployment?.id, "dpl_fixed")
        XCTAssertEqual(world.clock.sleeps, [5, 5])
        XCTAssertTrue(outcome.problems.isEmpty)
    }

    func testReadyWhileTheAddressAnswers500IsNotLiveAndTheRuntimeErrorIsRead() async throws {
        let world = world()
        world.runner.recorded("ls-commit", "inspect-fixed")
        world.runner.on("vercel logs --deployment dpl_fixed --query level:error --limit 5 --json", Recorded.result("logs"))
        world.live(500, health: 500, says: "A server error has occurred\n\nFUNCTION_INVOCATION_FAILED")
        let outcome = try await world.call(.watch)
        XCTAssertEqual(outcome.facts.deployment?.state, "READY")
        XCTAssertEqual(outcome.facts.live?.status, 500)
        XCTAssertEqual(outcome.problems.map(\.kind), ["live", "health"])
        XCTAssertTrue(outcome.problems[0].text.contains("answers 500: the deployment is ready and the site is not"), outcome.problems[0].text)
        XCTAssertEqual(outcome.facts.log, ["error | GET /api/report 500 | Error: EROFS: read-only file system, open '/var/task/data/report.json'"])
    }

    func testASiteWithNoHealthRouteIsNotAProblemUnlessTheCallNamedOne() async throws {
        let world = world()
        world.runner.recorded("ls-commit", "inspect-fixed")
        world.live(200, health: 404, says: "The page could not be found")
        let outcome = try await world.call(.watch)
        XCTAssertEqual(outcome.facts.live?.health?.status, 404, "said as a fact")
        XCTAssertTrue(outcome.problems.isEmpty, "not every site has /api/health")
        world.http.on(World.live + "/api/ping", 404, "The page could not be found")
        let asked = try await world.call(.watch) { $0.path = "api/ping" }
        XCTAssertEqual(asked.facts.live?.health?.path, "/api/ping")
        XCTAssertEqual(asked.problems.map(\.kind), ["health"])
    }

    func testAnAddressThatDoesNotAnswerIsAProblem() async throws {
        let world = world()
        world.runner.recorded("ls-commit", "inspect-fixed")
        let outcome = try await world.call(.watch)
        XCTAssertNil(outcome.facts.live?.status)
        XCTAssertEqual(outcome.problems.map(\.kind), ["live"])
        XCTAssertTrue(outcome.problems[0].text.contains("did not answer"), outcome.problems[0].text)
    }

    func testANamedDeploymentIsWatchedAtItsOwnAddress() async throws {
        let world = world()
        world.runner.recorded("inspect-feature")
        world.live(at: "https://tidewater-site-feature-tidewater.vercel.app")
        let outcome = try await world.call(.watch) { $0.deployment = "dpl_feature" }
        XCTAssertEqual(outcome.facts.deployment?.target, "preview")
        XCTAssertEqual(outcome.facts.live?.address, "https://tidewater-site-feature-tidewater.vercel.app", "a preview has no alias: its own address is asked")
        XCTAssertEqual(world.runner.vercel, ["vercel whoami --json", "vercel inspect dpl_feature --json"])
    }

    func testAShortCommitIsMadeFullBeforeVercelIsAsked() async throws {
        let world = world(head: World.first)
        world.runner.git("rev-parse --verify --quiet 4444444^{commit}", World.fixed)
        world.runner.recorded("ls-commit", "inspect-fixed")
        world.live()
        let outcome = try await world.call(.watch) { $0.commit = "4444444" }
        XCTAssertEqual(outcome.facts.commit, World.fixed)
        XCTAssertTrue(world.runner.vercel.contains(World.listed(World.fixed)))
    }

    func testACommitGitDoesNotKnowIsRefused() async {
        let world = world()
        world.runner.git("rev-parse --verify --quiet nothere^{commit}", status: 1)
        guard case .call(let reasons)? = await world.refusal(.watch, { $0.commit = "nothere" }) else { return XCTFail("not a call refusal") }
        XCTAssertTrue(reasons[0].contains("`nothere`, which this folder's git does not know"), reasons[0])
    }

    func testAFolderWithNoHeadIsRefusedWithWhatToGive() async {
        let world = World()
        world.link()
        world.runner.git("rev-parse HEAD", status: 128)
        guard case .call(let reasons)? = await world.refusal(.watch) else { return XCTFail("not a call refusal") }
        XCTAssertTrue(reasons[0].contains("give `commit` or `deployment`"), reasons[0])
    }

    func testAGitLabRemoteIsAskedByItsOwnKey() async throws {
        let world = World()
        world.link()
        world.git(remote: "git@gitlab.com:tidewater/tidewater-site.git")
        world.runner.on("vercel ls tidewater-site --json --limit 5 --meta gitlabCommitSha=\(World.fixed)", Recorded.result("ls-commit"))
        world.runner.recorded("inspect-fixed")
        world.live()
        let outcome = try await world.call(.watch)
        XCTAssertEqual(outcome.facts.deployment?.id, "dpl_fixed")
    }
}
