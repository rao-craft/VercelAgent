import XCTest
@testable import VercelCore

/// `setup`: the CLI installed with npm or updated, read back by its version, refused where nothing may change, and
/// what npm refuses said by whose it is to fix. npm answers as its output reads (npm 10).
final class SetupTests: XCTestCase {
    func testWithTheCLIThereNothingIsInstalled() async throws {
        let world = World()
        world.runner.on("vercel --version", CommandResult(stdout: "68.6.0\n", stderr: "Vercel CLI 68.6.0\n"))
        let outcome = try await world.call(.setup, moment: .craft)
        XCTAssertEqual(outcome.facts.did, "present")
        XCTAssertEqual(outcome.facts.cli, CLIFact(tool: "vercel", version: "68.6.0", path: "/made/up/bin/vercel"))
        XCTAssertEqual(outcome.expected, [VercelExpected(.cli, "vercel")])
        XCTAssertEqual(outcome.made, [VercelMade(.cli, "vercel")])
        XCTAssertEqual(world.runner.labels, ["vercel --version"], "no install, and no whoami: setup is about this Mac")
        XCTAssertTrue(outcome.notes[0].contains("`login` signs it in"), outcome.notes[0])
    }

    func testWithNoCLIItIsInstalledWithNpmAndReadBack() async throws {
        let world = World()
        world.tools = ["npm", "npx", "git"]
        let tools = world.toolbox
        world.runner.on("npm i -g vercel") { _ in
            tools.all.insert("vercel")
            return CommandResult(stdout: "\nadded 2 packages in 9s\n")
        }
        world.runner.on("vercel --version", CommandResult(stdout: "68.6.0\n"))
        let outcome = try await world.call(.setup, moment: .test)
        XCTAssertEqual(world.runner.labels, ["npm i -g vercel", "vercel --version"])
        let install = try XCTUnwrap(world.runner.commands.first)
        XCTAssertEqual(install.executable, "/made/up/bin/npm", "npm found by its name on the PATH")
        XCTAssertEqual(install.arguments, ["i", "-g", "vercel"])
        XCTAssertEqual(install.seconds, 900, "the CLI downloads a native binary of its own")
        XCTAssertEqual(outcome.facts.did, "installed")
        XCTAssertEqual(outcome.facts.cli, CLIFact(tool: "vercel", version: "68.6.0", path: "/made/up/bin/vercel"))
        XCTAssertEqual(outcome.made, [VercelMade(.cli, "vercel")])
        XCTAssertEqual(outcome.problems, [])
        XCTAssertTrue(world.notes.all.contains { $0.contains("installing Vercel's CLI") }, "\(world.notes.all)")
    }

    func testACLIOlderThanTheAgentReadsIsUpdated() async throws {
        let world = World()
        world.tools = ["vercel", "npm", "git"]
        world.runner.on("vercel --version", CommandResult(stdout: "50.1.0\n"), CommandResult(stdout: "68.6.0\n"))
        world.runner.on("npm i -g vercel@latest", CommandResult(stdout: "\nchanged 2 packages in 7s\n"))
        let outcome = try await world.call(.setup, moment: .craft)
        XCTAssertEqual(world.runner.labels, ["vercel --version", "npm i -g vercel@latest", "vercel --version"])
        XCTAssertEqual(outcome.facts.did, "updated")
        XCTAssertEqual(outcome.facts.cli?.version, "68.6.0")
        XCTAssertTrue(outcome.notes[0].contains("older than the 68"), outcome.notes[0])
    }

    func testAnUpdateThatLeavesTheOldOneFirstIsAProblem() async throws {
        let world = World()
        world.tools = ["vercel", "npm", "git"]
        world.runner.on("vercel --version", CommandResult(stdout: "50.1.0\n"))
        world.runner.on("npm i -g vercel@latest", CommandResult(stdout: "\nchanged 2 packages in 7s\n"))
        let outcome = try await world.call(.setup, moment: .craft)
        XCTAssertEqual(outcome.made, [], "the read-back did not show it")
        XCTAssertEqual(outcome.problems.map(\.kind), ["read-back"])
        XCTAssertTrue(outcome.problems[0].text.contains("says 50.1.0"), outcome.problems[0].text)
    }

    func testInstalledOffThePathItIsFoundWhereNpmPutItAndSaid() async throws {
        let world = World()
        world.tools = ["npm", "npx", "git"]
        let tools = world.toolbox
        world.runner.on("npm i -g vercel") { _ in
            tools.all.insert("/made/up/npm/bin/vercel")
            return CommandResult(stdout: "\nadded 2 packages in 9s\n")
        }
        world.runner.on("npm prefix -g", CommandResult(stdout: "/made/up/npm\n"))
        world.runner.on("vercel --version", CommandResult(stdout: "68.6.0\n"))
        let outcome = try await world.call(.setup, moment: .craft)
        XCTAssertEqual(world.runner.labels, ["npm i -g vercel", "npm prefix -g", "vercel --version"])
        XCTAssertEqual(world.runner.commands.last?.executable, "/made/up/npm/bin/vercel")
        XCTAssertEqual(outcome.facts.cli, CLIFact(tool: "npx --yes vercel@latest", version: "68.6.0", path: "/made/up/npm/bin/vercel"),
                       "its calls go through npx until the PATH holds the folder")
        XCTAssertEqual(outcome.made, [VercelMade(.cli, "vercel")])
        XCTAssertEqual(outcome.problems.map(\.kind), ["path"])
        XCTAssertTrue(outcome.problems[0].text.contains("/made/up/npm/bin/vercel"), outcome.problems[0].text)
    }

    func testWithNoNodeItIsADeviceRefusalThatNamesBrew() async {
        let world = World()
        world.tools = ["git"]
        guard case .device(let reason)? = await world.refusal(.setup, moment: .craft) else { return XCTFail("not a device refusal") }
        XCTAssertTrue(reason.contains("`brew install node`"), reason)
        XCTAssertTrue(reason.contains("call `setup` again"), reason)
        XCTAssertTrue(world.runner.commands.isEmpty, "nothing was run")
    }

    func testANpmThatMayNotWriteItsFolderIsTheDevicesToFix() async {
        let world = World()
        world.tools = ["npm", "git"]
        world.runner.on("npm i -g vercel", CommandResult(status: 243, stderr: """
            npm error code EACCES
            npm error syscall mkdir
            npm error path /usr/local/lib/node_modules/vercel
            npm error errno -13
            npm error Error: EACCES: permission denied, mkdir '/usr/local/lib/node_modules/vercel'
            npm error A complete log of this run can be found in: /made/up/.npm/_logs/debug-0.log

            """))
        guard case .device(let reason)? = await world.refusal(.setup, moment: .craft) else { return XCTFail("not a device refusal") }
        XCTAssertTrue(reason.contains("EACCES: permission denied"), reason)
        XCTAssertTrue(reason.contains("npm config set prefix"), reason)
    }

    func testTheRegistryOutOfReachIsTriedAgain() async {
        let world = World()
        world.tools = ["npm", "git"]
        world.runner.on("npm i -g vercel", CommandResult(status: 1, stderr: """
            npm error code ENOTFOUND
            npm error syscall getaddrinfo
            npm error errno ENOTFOUND
            npm error network request to https://registry.npmjs.org/vercel failed, reason: getaddrinfo ENOTFOUND registry.npmjs.org

            """))
        guard case .reach(let reason)? = await world.refusal(.setup, moment: .craft) else { return XCTFail("not a reach refusal") }
        XCTAssertTrue(reason.contains("registry could not be reached"), reason)
    }

    func testAnInstallThatGivesNoAnswerIsEndedAsReach() async {
        let world = World()
        world.tools = ["npm", "git"]
        world.runner.on("npm i -g vercel", CommandResult(status: 124, timedOut: true))
        guard case .reach(let reason)? = await world.refusal(.setup, moment: .craft) else { return XCTFail("not a reach refusal") }
        XCTAssertTrue(reason.contains("gave no answer in 900 seconds"), reason)
    }

    func testWhereNothingMayChangeSetupIsAPlanStep() async {
        for moment in [VercelMoment.sourcing, .strategizing] {
            let world = World()
            world.tools = ["npm"]
            guard case .call(let reasons)? = await world.refusal(.setup, moment: moment) else { return XCTFail("not a call refusal") }
            XCTAssertTrue(reasons[0].contains("Put it in the plan as a step: \"Install Vercel's CLI on this Mac with `npm i -g vercel`: `vercel` with {\"action\": \"setup\"}\""), reasons[0])
            XCTAssertTrue(world.runner.commands.isEmpty)
        }
    }
}
