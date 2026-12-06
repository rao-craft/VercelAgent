import XCTest
@testable import VercelCore

/// How the CLI is found and run, and how what it refuses becomes a refusal that names its fix.
final class CLITests: XCTestCase {
    func testItRunsVercelWhenItIsOnThePath() async throws {
        let world = World()
        _ = try await world.call(.whoami)
        let command = try XCTUnwrap(world.runner.commands.first)
        XCTAssertEqual(command.executable, "/made/up/bin/vercel", "found by its name on the PATH, never by a path written in the agent")
        XCTAssertEqual(command.arguments, ["whoami", "--json", "--non-interactive", "--no-color"])
        XCTAssertNil(command.input, "standard input is closed: nothing can wait on a prompt")
        XCTAssertEqual(command.directory, world.folder.path)
        XCTAssertEqual(command.seconds, 120, "each call has its time limit")
    }

    func testWithoutVercelItRunsItThroughNpx() async throws {
        let world = World()
        world.tools = ["npx", "git"]
        _ = try await world.call(.whoami)
        let command = try XCTUnwrap(world.runner.commands.first)
        XCTAssertEqual(command.executable, "/made/up/bin/npx")
        XCTAssertEqual(command.arguments, ["--yes", "vercel@latest", "whoami", "--json", "--non-interactive", "--no-color"])
        XCTAssertEqual(command.label, "vercel whoami --json", "the label is the command as typed, whatever starts it")
    }

    func testWithNoCLIAndNoNpxItIsADeviceRefusalWithTheInstallLine() async {
        let world = World()
        world.tools = ["git"]
        let error = await world.refusal(.status)
        guard case .device(let reason)? = error else { return XCTFail("\(String(describing: error))") }
        XCTAssertTrue(reason.contains("npm i -g vercel"), reason)
        XCTAssertTrue(reason.contains("brew install node"), reason)
        XCTAssertTrue(reason.contains("vercel login"), reason)
        XCTAssertTrue(reason.contains("call `vercel` with {\"action\": \"setup\"}"), "the agent can install it itself: \(reason)")
        XCTAssertTrue(world.runner.commands.isEmpty, "nothing was run")
    }

    func testEveryCallIsNonInteractiveAndNamesItsTeam() async throws {
        let world = World()
        world.link()
        world.runner.recorded("env-ls")
        _ = try await world.call(.env)
        XCTAssertEqual(world.runner.vercel, ["vercel whoami --json", "vercel env ls --json --project tidewater-site"], "whoami first")
        for command in world.runner.commands {
            XCTAssertTrue(command.arguments.contains("--non-interactive"), command.label)
            XCTAssertTrue(command.arguments.contains("--no-color"), command.label)
        }
        XCTAssertEqual(Array(world.runner.commands[1].arguments.suffix(2)), ["--scope", "tidewater"], "an agent's saved team is ignored by the CLI, so the team rides every call")
    }

    func testACallThatGivesNoAnswerIsEndedAndRefusedAsReach() async {
        let world = World()
        world.runner.on("vercel whoami --json", CommandResult(status: 124, timedOut: true))
        let error = await world.refusal(.whoami)
        guard case .reach(let reason)? = error else { return XCTFail("\(String(describing: error))") }
        XCTAssertTrue(reason.contains("gave no answer in 120 seconds"), reason)
        XCTAssertTrue(reason.contains("Try again"), reason)
    }

    func testNobodySignedInIsAReachRefusalThatNamesLogin() async {
        let world = World()
        world.runner.recorded("whoami-signed-out")
        let error = await world.refusal(.status)
        guard case .reach(let reason)? = error else { return XCTFail("\(String(describing: error))") }
        XCTAssertTrue(reason.contains("call `vercel` with {\"action\": \"login\"}"), "the agent can start the sign-in itself: \(reason)")
        XCTAssertTrue(reason.contains("run `vercel login`"), reason)
        XCTAssertTrue(reason.contains("Never ask the person for a password or a token in the chat"), reason)
        XCTAssertEqual(world.runner.vercel, ["vercel whoami --json"], "nothing else is run for somebody who is not signed in")
    }

    func testTheLoginLineIsTheOneThisMacCanRun() async {
        let world = World()
        world.tools = ["npx"]
        world.runner.recorded("whoami-signed-out")
        guard case .reach(let reason)? = await world.refusal(.whoami) else { return XCTFail("not a reach refusal") }
        XCTAssertTrue(reason.contains("`npx --yes vercel@latest login`"), reason)
    }

    func testALoginThatEndsMidCallIsReachToo() async {
        let world = World()
        world.link()
        world.runner.recorded("ls-signed-out")
        world.runner.on("vercel api /v9/projects/tidewater-site --raw", Recorded.result("ls-signed-out"))
        guard case .reach(let reason)? = await world.refusal(.status) else { return XCTFail("not a reach refusal") }
        XCTAssertTrue(reason.contains("vercel login"), reason)
    }

    func testAnOldCLIIsADeviceRefusalThatNamesTheUpdate() async {
        let world = World()
        world.runner.on("vercel whoami --json", CommandResult(status: 2, stderr: "✗ unknown or unexpected option: --non-interactive\n"))
        guard case .device(let reason)? = await world.refusal(.whoami) else { return XCTFail("not a device refusal") }
        XCTAssertTrue(reason.contains("npm i -g vercel@latest"), reason)
        XCTAssertTrue(reason.contains("{\"action\": \"setup\"}"), reason)
    }

    func testANetworkThatIsDownIsReach() async {
        let world = World()
        world.runner.on("vercel whoami --json", CommandResult(status: 1, stderr: "Error: getaddrinfo ENOTFOUND api.vercel.com\n"))
        guard case .reach(let reason)? = await world.refusal(.whoami) else { return XCTFail("not a reach refusal") }
        XCTAssertTrue(reason.contains("ENOTFOUND"), reason)
    }

    func testWhatTheCLIRefusesIsACallRefusalInItsOwnWords() async {
        let world = World()
        world.link()
        world.runner.recorded("inspect-missing")
        guard case .call(let reasons)? = await world.refusal(.inspect, { $0.deployment = "dpl_nothing" }) else { return XCTFail("not a call refusal") }
        XCTAssertEqual(reasons.count, 1)
        XCTAssertTrue(reasons[0].contains("`vercel inspect dpl_nothing --json`"), reasons[0])
        XCTAssertTrue(reasons[0].contains("Can't find the deployment \"dpl_nothing\""), reasons[0])
    }

    func testAFailureIsReadFromADocumentOrALine() {
        let document = CLIFailure.said(CommandResult(status: 1, stdout: "{\"status\": \"error\", \"reason\": \"not_linked\", \"message\": \"Not linked.\", \"hint\": \"Link it.\", \"next\": [{\"command\": \"vercel link\"}]}"))
        XCTAssertEqual(document.reason, "not_linked")
        XCTAssertEqual(document.message, "Not linked.")
        XCTAssertEqual(document.next, ["vercel link"])
        let line = CLIFailure.said(CommandResult(status: 1, stderr: "<claude-code-hint v=\"1\" />\nError: The specified scope does not exist\nLearn More: https://err.sh/vercel/scope-not-existent\n"))
        XCTAssertEqual(line.message, "The specified scope does not exist")
        XCTAssertEqual(CLIFailure.said(CommandResult(status: 3)).message, "it exited 3 and said nothing")
    }

    func testAnAddressKeepsItsSchemeOrGetsOne() {
        XCTAssertEqual(CLIText.address("tidewater-site.vercel.app"), "https://tidewater-site.vercel.app", "`ls` and `inspect` write a bare host")
        XCTAssertEqual(CLIText.address("https://tidewater-site.vercel.app"), "https://tidewater-site.vercel.app", "`deploy` writes the scheme")
        XCTAssertEqual(CLIText.address("http://127.0.0.1:4000/d/dpl_one"), "http://127.0.0.1:4000/d/dpl_one")
    }
}
