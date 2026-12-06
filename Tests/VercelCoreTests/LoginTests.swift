import XCTest
@testable import VercelCore

/// `login`: who is signed in; the CLI's sign-in started on its own and answered at once with its page; read back by a
/// later call; asked for as a token when it cannot start; and the token the host holds, in the CLI's environment alone.
/// The sign-in here starts nothing (`FakeDetacher`): `DetachedLoginTests` runs it on a stand-in.
final class LoginTests: XCTestCase {
    static let page = "https://vercel.com/oauth/device?user_code=WDJB-MJHT"
    static let token = "made-up-token-7f3a9c0000"

    func signedOut() -> World {
        let world = World()
        world.runner.recorded("whoami-signed-out")
        return world
    }

    var kept: (World) -> LoginState? { { LoginState.read($0.support.path) } }

    // MARK: The CLI's own login

    func testSignedInAlreadyItSaysWhoAndStartsNothing() async throws {
        let world = World()
        let outcome = try await world.call(.login, moment: .sourcing)
        XCTAssertEqual(outcome.facts.did, "signed-in")
        XCTAssertEqual(outcome.facts.user, "mara")
        XCTAssertEqual(outcome.facts.login, LoginFact(state: "signed-in", via: "cli"))
        XCTAssertEqual(outcome.expected, [], "a sign-in is a look: it makes nothing, and says what it did in `did` and `login`")
        XCTAssertEqual(outcome.made, [])
        XCTAssertEqual(outcome.interactions, [])
        XCTAssertTrue(world.detacher.started.isEmpty)
    }

    func testNobodySignedInTheSignInIsStartedAndItsPageAnsweredAtOnce() async throws {
        let world = signedOut()
        let outcome = try await world.call(.login, moment: .sourcing)
        XCTAssertEqual(outcome.interactions, [.signin(url: Self.page, code: "WDJB-MJHT")])
        XCTAssertEqual(outcome.facts.did, "started")
        XCTAssertEqual(outcome.facts.login?.state, "waiting")
        XCTAssertEqual(outcome.facts.login?.url, Self.page)
        XCTAssertEqual(outcome.expected, [], "nothing is owed yet: the approval is the person's")
        XCTAssertTrue(outcome.notes[0].contains("the person opens \(Self.page) (it shows the code WDJB-MJHT) and approves it"), outcome.notes[0])
        XCTAssertTrue(outcome.notes[1].contains("secret `VERCEL_TOKEN`"), outcome.notes[1])
        XCTAssertEqual(world.clock.sleeps, [], "answered as soon as the page was there, without waiting on the person")

        let started = try XCTUnwrap(world.detacher.started.first)
        XCTAssertEqual(started.label, "vercel login")
        XCTAssertEqual(started.executable, "/made/up/bin/vercel")
        XCTAssertEqual(started.arguments, ["login", "--non-interactive", "--no-color"])
        XCTAssertEqual(started.directory, world.support.path, "it runs in the agent's own folder, never the project's")
        XCTAssertEqual(started.secrets, [])
        XCTAssertEqual(world.runner.labels, ["vercel whoami --json"])

        let state = try XCTUnwrap(kept(world), "kept in the folder the host keeps for the agent")
        XCTAssertEqual(state.url, Self.page)
        XCTAssertEqual(state.code, "WDJB-MJHT")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: world.folder.path), [], "nothing is written into the project")
    }

    func testThroughNpxTheSignInStartsTheSameWay() async throws {
        let world = signedOut()
        world.tools = ["npx", "git"]
        _ = try await world.call(.login)
        XCTAssertEqual(world.detacher.started.first?.executable, "/made/up/bin/npx")
        XCTAssertEqual(world.detacher.started.first?.arguments, ["--yes", "vercel@latest", "login", "--non-interactive", "--no-color"])
    }

    func testWithNoCLIItIsADeviceRefusalThatNamesSetup() async {
        let world = World()
        world.tools = ["git"]
        guard case .device(let reason)? = await world.refusal(.login) else { return XCTFail("not a device refusal") }
        XCTAssertTrue(reason.contains("{\"action\": \"setup\"}"), reason)
        XCTAssertTrue(world.detacher.started.isEmpty)
    }

    func testASecondLoginWhileItWaitsAnswersTheSameSignInAndStartsNoOther() async throws {
        let world = signedOut()
        _ = try await world.call(.login)
        let again = try await world.call(.login)
        XCTAssertEqual(again.facts.did, "waiting")
        XCTAssertEqual(again.interactions, [.signin(url: Self.page, code: "WDJB-MJHT")])
        XCTAssertTrue(again.notes[0].contains("is still waiting for the person"), again.notes[0])
        XCTAssertEqual(world.detacher.started.count, 1)
    }

    func testOnceThePersonApprovesLoginReadsItBackAndLetsTheSignInGo() async throws {
        let world = signedOut()
        _ = try await world.call(.login)
        let pid = try XCTUnwrap(kept(world)?.process.pid)
        world.detacher.leave(pid)
        world.runner.recorded("whoami")
        let outcome = try await world.call(.login)
        XCTAssertEqual(outcome.facts.did, "signed-in")
        XCTAssertEqual(outcome.facts.login?.state, "signed-in")
        XCTAssertNil(kept(world), "the sign-in is over")
        XCTAssertFalse(FileManager.default.fileExists(atPath: LoginState.log(world.support.path)), "and the CLI's output with it")
    }

    func testAnyCallReadsItBackAndEndsASignInStillRunning() async throws {
        let world = signedOut()
        _ = try await world.call(.login)
        let pid = try XCTUnwrap(kept(world)?.process.pid)
        world.runner.recorded("whoami")
        let outcome = try await world.call(.whoami)
        XCTAssertEqual(outcome.facts.user, "mara")
        XCTAssertNil(kept(world))
        XCTAssertEqual(world.detacher.ended, [pid], "signed in some other way: the sign-in that waited is ended")
    }

    func testACallRefusedWhileTheSignInWaitsSaysWhereToApproveIt() async throws {
        let world = signedOut()
        _ = try await world.call(.login)
        guard case .reach(let reason)? = await world.refusal(.status) else { return XCTFail("not a reach refusal") }
        XCTAssertTrue(reason.contains("Not signed in to Vercel"), reason)
        XCTAssertTrue(reason.contains("is waiting for the person: they open \(Self.page) (code WDJB-MJHT)"), reason)
    }

    func testASignInThatEndedWithoutOneIsStartedAgainAndSaysSo() async throws {
        let world = signedOut()
        _ = try await world.call(.login)
        world.detacher.leave(try XCTUnwrap(kept(world)?.process.pid))
        try Data("Error: Timed out waiting for authentication. Please try again.\n".utf8).write(to: URL(fileURLWithPath: LoginState.log(world.support.path)))
        let outcome = try await world.call(.login)
        XCTAssertEqual(world.detacher.started.count, 2)
        XCTAssertEqual(outcome.facts.did, "started")
        XCTAssertTrue(outcome.notes[0].contains("ended without one (Timed out waiting for authentication. Please try again.)"), outcome.notes[0])
    }

    func testASignInOlderThanItsCodeIsEndedAndStartedAgain() async throws {
        let world = signedOut()
        _ = try await world.call(.login)
        let first = try XCTUnwrap(kept(world)?.process.pid)
        try await world.clock.sleep(CLILogin.window + 1)
        _ = try await world.call(.login)
        XCTAssertEqual(world.detacher.ended, [first])
        XCTAssertEqual(world.detacher.started.count, 2)
        XCTAssertNotEqual(kept(world)?.process.pid, first)
    }

    func testASignInThatGivesNoPageInItsTimeSaysItIsStartingAndALaterCallAnswersThePage() async throws {
        let world = signedOut()
        world.detacher.prints = nil
        let starting = try await world.call(.login)
        XCTAssertEqual(starting.facts.did, "starting")
        XCTAssertEqual(starting.interactions, [])
        XCTAssertEqual(world.clock.waited, 45, accuracy: 0.5, "it waits for the page for its time, never for the person")
        try Data("\n  Visit \(Self.page)\n".utf8).write(to: URL(fileURLWithPath: LoginState.log(world.support.path)))
        let later = try await world.call(.login)
        XCTAssertEqual(later.facts.did, "waiting")
        XCTAssertEqual(later.interactions, [.signin(url: Self.page, code: "WDJB-MJHT")])
        XCTAssertEqual(world.detacher.started.count, 1)
    }

    func testASignInThatCannotStartAsksForATokenInstead() async throws {
        let world = signedOut()
        world.detacher.prints = "Error: `vercel login` needs a person, and this stand-in has none to ask.\n"
        world.detacher.stays = false
        let outcome = try await world.call(.login, moment: .strategizing)
        XCTAssertEqual(outcome.interactions, [.token])
        XCTAssertEqual(outcome.facts.did, "asked")
        XCTAssertEqual(outcome.facts.login?.state, "signed-out", "not signed in: the call fell short, and says so")
        XCTAssertEqual(outcome.made, [])
        XCTAssertEqual(outcome.problems.map(\.kind), ["login"])
        XCTAssertTrue(outcome.problems[0].text.contains("`vercel login` needs a person"), outcome.problems[0].text)
        XCTAssertTrue(outcome.problems[0].text.contains("secret `VERCEL_TOKEN`"), outcome.problems[0].text)
        XCTAssertNil(kept(world))
    }

    func testASignInThatCannotReachVercelIsTriedAgain() async {
        let world = signedOut()
        world.detacher.prints = "Error: getaddrinfo ENOTFOUND vercel.com\n"
        world.detacher.stays = false
        guard case .reach(let reason)? = await world.refusal(.login) else { return XCTFail("not a reach refusal") }
        XCTAssertTrue(reason.contains("ENOTFOUND"), reason)
    }

    // MARK: The token the host holds

    func testWithATokenEveryCLICallCarriesItInItsEnvironmentAndNeverInItsWords() async throws {
        let world = World()
        world.token = Self.token
        world.link()
        world.git()
        world.runner.recorded("env-ls")
        let login = try await world.call(.login, moment: .sourcing)
        XCTAssertEqual(login.facts.login, LoginFact(state: "signed-in", via: "token"))
        XCTAssertTrue(login.notes[0].contains("with the token the host holds (`VERCEL_TOKEN`)"), login.notes[0])
        XCTAssertTrue(world.detacher.started.isEmpty, "no sign-in is started over a token")
        _ = try await world.call(.env)
        let vercel = world.runner.commands.filter { $0.label.hasPrefix("vercel ") }
        XCTAssertEqual(vercel.count, 3)
        for command in vercel {
            XCTAssertEqual(command.secrets.map(\.name), ["VERCEL_TOKEN"], command.label)
            XCTAssertFalse((command.arguments + [command.label, command.input ?? ""]).joined(separator: " ").contains(Self.token), "never a word: \(command.label)")
            XCTAssertFalse("\(command)".contains(Self.token), "a command printed says the secret's name")
            XCTAssertFalse(String(reflecting: command).contains(Self.token))
        }
        XCTAssertTrue(world.runner.commands.filter { $0.label.hasPrefix("git ") }.allSatisfy(\.secrets.isEmpty), "git never gets it")
        XCTAssertFalse(login.everything.contains(Self.token))
    }

    func testATokenVercelRefusesIsAskedForAgain() async throws {
        let world = signedOut()
        world.token = Self.token
        let outcome = try await world.call(.login)
        XCTAssertEqual(outcome.interactions, [.token])
        XCTAssertEqual(outcome.facts.login, LoginFact(state: "signed-out", via: "token"))
        XCTAssertTrue(outcome.problems[0].text.contains("Vercel refused the `VERCEL_TOKEN` the host holds"), outcome.problems[0].text)
        XCTAssertTrue(world.detacher.started.isEmpty)
    }

    func testARefusedTokenIsAReachRefusalThatNamesLogin() async {
        let world = signedOut()
        world.token = Self.token
        guard case .reach(let reason)? = await world.refusal(.status) else { return XCTFail("not a reach refusal") }
        XCTAssertTrue(reason.contains("Vercel refused the `VERCEL_TOKEN`"), reason)
        XCTAssertTrue(reason.contains("{\"action\": \"login\"}"), reason)
    }

    func testATokenTheCLISaysBackIsNeverSaid() async {
        let world = World()
        world.token = Self.token
        world.link()
        world.runner.on("vercel inspect dpl_nothing --json", CommandResult(status: 1, stderr: "Error: request with token \(Self.token) was refused for dpl_nothing\n"))
        guard case .call(let reasons)? = await world.refusal(.inspect, { $0.deployment = "dpl_nothing" }) else { return XCTFail("not a call refusal") }
        XCTAssertFalse(reasons.joined().contains(Self.token), reasons.joined())
        XCTAssertTrue(reasons.joined().contains("[secret VERCEL_TOKEN]"), reasons.joined())
    }

    // MARK: The page a sign-in gives

    func testThePageIsReadAsTheCLIPrintsItWithAndWithoutATerminal() {
        // With no terminal (68.6.0): the page with the code in it.
        XCTAssertEqual(DeviceFlow("\n  Visit \(Self.page)\n\nWaiting for authentication...\n"), DeviceFlow(url: Self.page, code: "WDJB-MJHT"))
        // With a terminal that draws links: the link's address, and the code said after it.
        let linked = "  Visit \u{1B}[1m\u{1B}]8;;\(Self.page)\u{1B}\\vercel.com/oauth/device\u{1B}]8;;\u{1B}\\\u{1B}[22m and enter \u{1B}[1mWDJB-MJHT\u{1B}[22m\n"
        XCTAssertEqual(DeviceFlow(linked), DeviceFlow(url: Self.page, code: "WDJB-MJHT"))
        // A bare host after `Visit`, and a code said beside it.
        XCTAssertEqual(DeviceFlow("Visit vercel.com/oauth/device and enter WDJB-MJHT."), DeviceFlow(url: "https://vercel.com/oauth/device", code: "WDJB-MJHT"))
        // An error's link is no sign-in page.
        XCTAssertNil(DeviceFlow("Error: No existing credentials found.\nLearn More: https://err.sh/vercel/no-credentials-found\n"))
        XCTAssertNil(DeviceFlow(""))
        XCTAssertNil(DeviceFlow("Waiting for authentication..."))
    }
}
