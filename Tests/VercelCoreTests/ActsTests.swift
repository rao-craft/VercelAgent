import XCTest
@testable import VercelCore

/// The acts: each does its work through the CLI, reads back what it did, and says it as made, expected and problems.
final class ActsTests: XCTestCase {
    static let token = "tide-secret-value-7f3a9c"
    static let unpushedHead = String(repeating: "9", count: 40)
    static let empty = String(repeating: "a", count: 40)

    // MARK: link

    /// The CLI's `link`, as it was recorded leaving a folder: the link, `.vercel` and `.env*` in `.gitignore`, and a
    /// token line in `.env.local`.
    func linking(_ world: World, created: Bool = false, project: String = "tidewater-site") {
        let folder = world.folder
        world.runner.on("vercel link --yes --project \(project) --json") { _ in
            func append(_ name: String, _ text: String) {
                let file = folder.appendingPathComponent(name)
                let was = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? Data((was + text).utf8).write(to: file)
            }
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(".vercel/project.json"))
            append(".vercel/project.json", "{\"projectId\":\"prj_91e88231922dbc7d1e61cf65\",\"orgId\":\"team_tidewater\",\"projectName\":\"\(project)\"}")
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(".vercel/README.txt"))
            append(".vercel/README.txt", "> Why do I have a folder named \".vercel\" in my project?\n")
            let ignore = (try? String(contentsOf: folder.appendingPathComponent(".gitignore"), encoding: .utf8)) ?? ""
            if !ignore.components(separatedBy: "\n").contains(".vercel") { append(".gitignore", ".vercel\n") }
            let env = (try? String(contentsOf: folder.appendingPathComponent(".env.local"), encoding: .utf8)) ?? ""
            append(".env.local", (env.isEmpty ? "" : "\n") + "# Created by Vercel CLI\nVERCEL_OIDC_TOKEN=\"stand-in-oidc-not-a-token-91e88231\"\n")
            if !ignore.components(separatedBy: "\n").contains(".env*") { append(".gitignore", ".env*\n") }
            var result = Recorded.result("link")
            if created { result.stdout = result.stdout.replacingOccurrences(of: "\"projectCreated\": false", with: "\"projectCreated\": true") }
            return CommandResult(status: 0, stdout: result.stdout.replacingOccurrences(of: "tidewater-site", with: project))
        }
    }

    func testLinkPutsBackWhatLinkingChangesBesideTheLink() async throws {
        let world = World()
        world.write(".gitignore", "node_modules\n")
        world.write(".env.local", "API_TOKEN=keep-me-1234\n")
        world.runner.recorded("project")
        linking(world)
        let outcome = try await world.call(.link, moment: .craft) { $0.project = "tidewater-site"; $0.team = "tidewater" }
        XCTAssertEqual(world.read(".env.local"), "API_TOKEN=keep-me-1234\n", "as it was: no token line")
        XCTAssertEqual(world.read(".gitignore"), "node_modules\n.vercel\n", "the `.env*` line is gone; the link's own line stays")
        XCTAssertNotNil(world.read(".vercel/project.json"))
        XCTAssertEqual(outcome.facts.did, "linked")
        XCTAssertEqual(outcome.expected, [VercelExpected(.link, "tidewater/tidewater-site")])
        XCTAssertEqual(outcome.made, [VercelMade(.link, "tidewater/tidewater-site", path: ".vercel/project.json", state: .written)])
        XCTAssertEqual(outcome.paths, [".vercel/project.json", ".vercel/README.txt", ".gitignore"], "every file the call left changed, and not `.env.local`")
        XCTAssertTrue(outcome.notes.contains(".env.local was put back as it was: the link had written a token line into it."), "\(outcome.notes)")
        XCTAssertTrue(outcome.notes.contains("The `.env*` line the link added to .gitignore was taken out again."), "\(outcome.notes)")
        XCTAssertTrue(outcome.problems.isEmpty)
        XCTAssertEqual(Routes.read(world.support.path).folders[world.folder.path]?.project, "tidewater-site", "the route is kept")
        XCTAssertFalse(outcome.everything.contains("stand-in-oidc"), "the token line is in no answer")
    }

    func testLinkRemovesAnEnvFileItMadeAndLeavesAFolderWithNoIgnoreFileOnlyTheLinksLine() async throws {
        let world = World()
        world.runner.recorded("project")
        linking(world)
        let outcome = try await world.call(.link) { $0.project = "tidewater-site"; $0.team = "tidewater" }
        XCTAssertNil(world.read(".env.local"), "it was not there before, so it is not there after")
        XCTAssertEqual(world.read(".gitignore"), ".vercel\n")
        XCTAssertTrue(outcome.notes.contains(".env.local was removed again: the link had made it to hold a token line."), "\(outcome.notes)")
        XCTAssertFalse(outcome.paths.contains(".env.local"))
    }

    func testLinkLeavesAFolderThatAlreadyIgnoredBothExactlyAsItWas() async throws {
        let world = World()
        world.write(".gitignore", "node_modules\n.vercel\n.env*\n")
        world.write(".env.local", "NEXT_PUBLIC_API_URL=https://api.tidewater.example\n")
        world.runner.recorded("project")
        linking(world)
        let outcome = try await world.call(.link) { $0.project = "tidewater-site"; $0.team = "tidewater" }
        XCTAssertEqual(world.read(".gitignore"), "node_modules\n.vercel\n.env*\n", "a rule that was the project's own is not taken out")
        XCTAssertEqual(world.read(".env.local"), "NEXT_PUBLIC_API_URL=https://api.tidewater.example\n")
        XCTAssertEqual(outcome.paths, [".vercel/project.json", ".vercel/README.txt"])
    }

    func testLinkingAgainToTheSameProjectChangesNothing() async throws {
        let world = World()
        world.link()
        world.write(".vercel/README.txt", "> Why do I have a folder named \".vercel\" in my project?\n")
        world.write(".gitignore", ".vercel\n")
        world.runner.recorded("project")
        linking(world)
        let outcome = try await world.call(.link)
        XCTAssertEqual(outcome.made, [VercelMade(.link, "tidewater/tidewater-site", path: ".vercel/project.json", state: .unchanged)])
        XCTAssertEqual(outcome.paths, [])
    }

    func testLinkNeverMakesAProjectTheCallDidNotAskFor() async {
        let world = World()
        world.runner.recorded("project-missing", "projects")
        linking(world, project: "tidewater-blog")
        guard case .call(let reasons)? = await world.refusal(.link, { $0.project = "tidewater-blog"; $0.team = "tidewater" }) else { return XCTFail("not a call refusal") }
        XCTAssertTrue(reasons[0].contains("Team `tidewater` has no project `tidewater-blog`, and linking would make it"), reasons[0])
        XCTAssertTrue(reasons[0].contains("Its projects: `tidewater-site`") && reasons[0].contains("`create: true`"), reasons[0])
        XCTAssertFalse(world.runner.vercel.contains { $0.hasPrefix("vercel link") }, "the CLI's link, which would make it, never ran")
        XCTAssertNil(world.read(".vercel/project.json"))
    }

    func testLinkMakesANewProjectWhenTheCallSaysCreate() async throws {
        let world = World()
        world.runner.recorded("project-missing")
        linking(world, created: true, project: "tidewater-blog")
        let outcome = try await world.call(.link) { $0.project = "tidewater-blog"; $0.team = "tidewater"; $0.create = true }
        XCTAssertEqual(outcome.made.first?.name, "tidewater/tidewater-blog")
        XCTAssertTrue(outcome.notes.contains { $0.contains("The project `tidewater-blog` was made in `tidewater`") && $0.contains("first deployment to production") }, "\(outcome.notes)")
    }

    func testANewProjectNeedsItsTeamSaidWhenThereAreTwo() async {
        let world = World()
        world.runner.recorded("project-missing")
        guard case .call(let reasons)? = await world.refusal(.link, { $0.project = "tidewater-blog"; $0.create = true }) else { return XCTFail("not a call refusal") }
        XCTAssertTrue(reasons[0].contains("say which in `team` (`tidewater`, `quill-press`)"), reasons[0])
    }

    func testALinkThatFailsHalfWayIsStillPutBack() async {
        let world = World()
        world.write(".env.local", "API_TOKEN=keep-me-1234\n")
        world.runner.recorded("project")
        let folder = world.folder
        world.runner.on("vercel link --yes --project tidewater-site --json") { _ in
            try? Data("API_TOKEN=keep-me-1234\n\n# Created by Vercel CLI\nVERCEL_OIDC_TOKEN=\"x\"\n".utf8).write(to: folder.appendingPathComponent(".env.local"))
            return CommandResult(status: 1, stderr: "{\"status\": \"error\", \"reason\": \"api_error\", \"message\": \"Something went wrong linking.\"}\n")
        }
        guard case .call(let reasons)? = await world.refusal(.link, { $0.project = "tidewater-site"; $0.team = "tidewater" }) else { return XCTFail("not a call refusal") }
        XCTAssertTrue(reasons[0].contains("Something went wrong linking"), reasons[0])
        XCTAssertEqual(world.read(".env.local"), "API_TOKEN=keep-me-1234\n")
    }

    func testOnlyTheLineTheLinkAddedIsTakenOut() {
        XCTAssertEqual(LinkPutBack.without(".env*", in: "a\n.vercel\n.env*\n", unlessIn: "a\n"), "a\n.vercel\n")
        XCTAssertEqual(LinkPutBack.without(".env*", in: "a\r\n.vercel\r\n.env*\r\n", unlessIn: "a\r\n"), "a\r\n.vercel\r\n", "a file with Windows line ends keeps them")
        XCTAssertEqual(LinkPutBack.without(".env*", in: ".env*\n.vercel\n.env*\n", unlessIn: ".env*\n"), ".env*\n.vercel\n.env*\n", "the project's own rule stays")
        XCTAssertEqual(LinkPutBack.without(".env*", in: ".env*.example\n.env*\n", unlessIn: ""), ".env*.example\n", "the whole line, not a part of one")
    }

    // MARK: env-set

    /// A linked folder whose production serves `dpl_fixed`, which a redeploy builds again as `dpl_again`.
    func envWorld() -> World {
        let world = World()
        world.link()
        world.git()
        world.runner.recorded("ls-production", "redeploy", "inspect-again")
        return world
    }

    func testEnvSetGivesAPublicNameTheTypeItNeedsAndTheValueOnStandardInputOnly() async throws {
        let world = envWorld()
        let value = "https://harbor-7f3a.tidewater.example/site"
        world.write(".env.local", "API_TOKEN=\(Self.token)\nNEXT_PUBLIC_SITE_NAME=\(value)\n")
        world.runner.inTurn("vercel env ls --json --project tidewater-site", "env-ls", "env-ls-after")
        world.runner.recorded("env-add-config")
        world.live(says: "{\"ok\": true, \"env\": {\"NEXT_PUBLIC_API_URL\": true, \"NEXT_PUBLIC_SITE_NAME\": true}}")
        let outcome = try await world.call(.envSet, moment: .craft) { $0.name = "NEXT_PUBLIC_SITE_NAME"; $0.from = ".env.local" }

        let add = try XCTUnwrap(world.runner.commands.first { $0.label.hasPrefix("vercel env add") })
        XCTAssertEqual(add.label, "vercel env add NEXT_PUBLIC_SITE_NAME --environment production,preview --type config --force --yes --json --project tidewater-site",
                       "`config`: Vercel refuses a NEXT_PUBLIC_ name as a secret")
        XCTAssertEqual(add.input, value, "the value rides standard input")
        for command in world.runner.commands {
            XCTAssertFalse(command.arguments.joined(separator: " ").contains(value), "never an argument: \(command.label)")
            XCTAssertFalse(command.label.contains(value))
            if command.label != add.label { XCTAssertNil(command.input, command.label) }
        }
        XCTAssertFalse(outcome.everything.contains(value), outcome.everything)
        XCTAssertFalse(outcome.everything.contains(Self.token), "nor any other line of the file")
        XCTAssertFalse(world.notes.all.joined(separator: "\n").contains(value))

        XCTAssertEqual(outcome.facts.did, "added")
        XCTAssertEqual(outcome.expected, [VercelExpected(.env, "NEXT_PUBLIC_SITE_NAME"), VercelExpected(.deployment, "production")])
        XCTAssertEqual(outcome.made, [VercelMade(.env, "NEXT_PUBLIC_SITE_NAME"), VercelMade(.deployment, "production")])
        XCTAssertEqual(outcome.facts.envs, [EnvFact(name: "NEXT_PUBLIC_SITE_NAME", type: "config", targets: ["production", "preview"], branch: nil)], "read back from Vercel")
        XCTAssertEqual(outcome.facts.deployment?.id, "dpl_again", "production was built again")
        XCTAssertEqual(outcome.facts.deployment?.state, "READY")
        XCTAssertEqual(outcome.facts.live?.health?.named, true, "the health route of the new build names the variable")
        XCTAssertTrue(outcome.notes[0].contains("A `NEXT_PUBLIC_` name is compiled into the pages"), outcome.notes[0])
        XCTAssertTrue(outcome.problems.isEmpty, "\(outcome.problems)")
        XCTAssertTrue(world.runner.unanswered.isEmpty, "\(world.runner.unanswered)")
    }

    func testEnvSetStoresAnyOtherNameAsASecretReadFromTheEnvironmentByName() async throws {
        let world = envWorld()
        world.environment = ["TIDEWATER_API_TOKEN": Self.token]
        world.runner.inTurn("vercel env ls --json --project tidewater-site", "env-ls", "env-ls-after")
        world.runner.recorded("env-add-secret")
        world.live()
        let outcome = try await world.call(.envSet) { $0.name = "API_TOKEN"; $0.from = "TIDEWATER_API_TOKEN" }
        let add = try XCTUnwrap(world.runner.commands.first { $0.label.hasPrefix("vercel env add") })
        XCTAssertTrue(add.label.contains("--type secret"), add.label)
        XCTAssertEqual(add.input, Self.token)
        XCTAssertFalse(outcome.everything.contains(Self.token))
        XCTAssertEqual(outcome.facts.envs?.first?.type, "secret")
        XCTAssertEqual(outcome.facts.live?.health?.named, false, "this health route does not name it")
        XCTAssertTrue(outcome.notes.contains { $0.contains("does not name API_TOKEN, so it cannot say whether the build has it") }, "\(outcome.notes)")
        XCTAssertEqual(outcome.made, [VercelMade(.env, "API_TOKEN"), VercelMade(.deployment, "production")])
    }

    func testEnvSetSplitsDevelopmentOffAsConfig() async throws {
        let world = envWorld()
        world.environment = ["TIDEWATER_API_TOKEN": Self.token]
        func row(_ targets: String, _ type: String, _ visibility: String) -> String {
            "{\"key\": \"API_TOKEN\", \"type\": \"\(type)\", \"visibility\": \"\(visibility)\", \"target\": [\(targets)], \"gitBranch\": null}"
        }
        let after = "{\"envs\": [\(row("\"production\", \"preview\"", "sensitive", "secret")), \(row("\"development\"", "encrypted", "config"))]}"
        world.runner.on("vercel env ls --json --project tidewater-site", Recorded.result("env-ls"), CommandResult(stdout: after))
        world.runner.recorded("env-add-secret")
        world.runner.on("vercel env add API_TOKEN --environment development --type config --force --yes --json --project tidewater-site",
                        CommandResult(stdout: "{\"env\": \(row("\"development\"", "encrypted", "config")), \"outcome\": \"added\", \"replaced\": false}"))
        world.live()
        let outcome = try await world.call(.envSet) { $0.name = "API_TOKEN"; $0.from = "TIDEWATER_API_TOKEN"; $0.targets = ["development", "production", "preview"] }
        let adds = world.runner.vercel.filter { $0.hasPrefix("vercel env add") }
        XCTAssertEqual(adds.count, 2)
        XCTAssertTrue(adds[0].contains("--environment production,preview --type secret"), adds[0])
        XCTAssertTrue(adds[1].contains("--environment development --type config"), adds[1])
        XCTAssertTrue(outcome.notes[0].contains("secret for production and preview, config for development"), outcome.notes[0])
        XCTAssertTrue(outcome.problems.isEmpty, "\(outcome.problems)")
    }

    func testEnvSetSaysReplacedWhenTheNameWasThere() async throws {
        let world = envWorld()
        world.environment = ["URL": "https://api2.tidewater.example"]
        world.runner.recorded("env-ls")
        world.runner.on("vercel env add NEXT_PUBLIC_API_URL --environment production,preview --type config --force --yes --json --project tidewater-site",
                        Recorded.result("env-add-config"))
        world.live()
        let outcome = try await world.call(.envSet) { $0.name = "NEXT_PUBLIC_API_URL"; $0.from = "URL" }
        XCTAssertEqual(outcome.facts.did, "replaced")
        XCTAssertEqual(outcome.facts.live?.health?.named, true)
    }

    func testAValueTheCLIEchoesIsTakenOutOfTheRefusal() async {
        let world = envWorld()
        world.environment = ["TIDEWATER_API_TOKEN": Self.token]
        world.runner.recorded("env-ls")
        world.runner.on("vercel env add API_TOKEN*", CommandResult(status: 1, stdout: "{\"status\": \"error\", \"reason\": \"api_error\", \"message\": \"The value \\\"\(Self.token)\\\" is not allowed.\"}"))
        guard case .call(let reasons)? = await world.refusal(.envSet, { $0.name = "API_TOKEN"; $0.from = "TIDEWATER_API_TOKEN" }) else { return XCTFail("not a call refusal") }
        XCTAssertFalse(reasons.joined().contains(Self.token), reasons.joined())
        XCTAssertTrue(reasons[0].contains("The value \"‹value›\" is not allowed"), reasons[0])
    }

    func testAValueAHealthRouteEchoesIsTakenOutOfTheAnswer() async throws {
        let world = envWorld()
        world.environment = ["TIDEWATER_API_TOKEN": Self.token]
        world.runner.inTurn("vercel env ls --json --project tidewater-site", "env-ls", "env-ls-after")
        world.runner.recorded("env-add-secret")
        world.live(says: "{\"ok\": true, \"API_TOKEN\": \"\(Self.token)\"}")
        let outcome = try await world.call(.envSet) { $0.name = "API_TOKEN"; $0.from = "TIDEWATER_API_TOKEN" }
        XCTAssertFalse(outcome.everything.contains(Self.token), outcome.everything)
        XCTAssertEqual(outcome.facts.live?.health?.named, true)
    }

    func testEnvSetSaysWhenVercelDoesNotListWhatWasSent() async throws {
        let world = envWorld()
        world.environment = ["TIDEWATER_API_TOKEN": Self.token]
        world.runner.recorded("env-ls", "env-add-secret")
        world.live()
        let outcome = try await world.call(.envSet) { $0.name = "API_TOKEN"; $0.from = "TIDEWATER_API_TOKEN" }
        XCTAssertEqual(outcome.problems.first?.kind, "read-back")
        XCTAssertFalse(outcome.made.contains(VercelMade(.env, "API_TOKEN")), "what the read-back does not show is not made")
        XCTAssertTrue(outcome.expected.contains(VercelExpected(.env, "API_TOKEN")))
    }

    func testEnvSetForPreviewAloneRedeploysNothing() async throws {
        let world = envWorld()
        world.environment = ["TIDEWATER_API_TOKEN": Self.token]
        let after = "{\"envs\": [{\"key\": \"API_TOKEN\", \"type\": \"sensitive\", \"visibility\": \"secret\", \"target\": [\"preview\"]}]}"
        world.runner.on("vercel env ls --json --project tidewater-site", Recorded.result("env-ls"), CommandResult(stdout: after))
        world.runner.on("vercel env add API_TOKEN --environment preview --type secret --force --yes --json --project tidewater-site", Recorded.result("env-add-secret"))
        let outcome = try await world.call(.envSet) { $0.name = "API_TOKEN"; $0.from = "TIDEWATER_API_TOKEN"; $0.targets = ["preview"] }
        XCTAssertEqual(outcome.made, [VercelMade(.env, "API_TOKEN")])
        XCTAssertEqual(outcome.expected, [VercelExpected(.env, "API_TOKEN")])
        XCTAssertFalse(world.runner.vercel.contains { $0.hasPrefix("vercel redeploy") })
        XCTAssertTrue(outcome.notes.last!.contains("Nothing was redeployed"), outcome.notes.last!)
    }

    func testEnvSetWithNoProductionDeploymentSaysThereWasNothingToRedeploy() async throws {
        let world = envWorld()
        world.environment = ["TIDEWATER_API_TOKEN": Self.token]
        world.runner.inTurn("vercel env ls --json --project tidewater-site", "env-ls", "env-ls-after")
        world.runner.recorded("env-add-secret")
        world.runner.on("vercel ls tidewater-site --json --limit 1 --environment production", Recorded.result("ls-empty"))
        let outcome = try await world.call(.envSet) { $0.name = "API_TOKEN"; $0.from = "TIDEWATER_API_TOKEN" }
        XCTAssertEqual(outcome.expected, [VercelExpected(.env, "API_TOKEN")])
        XCTAssertTrue(outcome.notes.last!.contains("no production deployment yet"), outcome.notes.last!)
    }

    func testEnvSetWithNoValueToReadSendsNothing() async {
        let world = envWorld()
        guard case .call(let reasons)? = await world.refusal(.envSet, { $0.name = "API_TOKEN"; $0.from = ".env.production" }) else { return XCTFail("not a call refusal") }
        XCTAssertTrue(reasons[0].contains("neither a file here nor a variable"), reasons[0])
        XCTAssertEqual(world.runner.vercel, ["vercel whoami --json"])
    }

    func testARedeployThatFailsAfterEnvSetIsAProblemAndTheVariableIsStillMade() async throws {
        let world = envWorld()
        world.environment = ["TIDEWATER_API_TOKEN": Self.token]
        world.runner.inTurn("vercel env ls --json --project tidewater-site", "env-ls", "env-ls-after")
        world.runner.recorded("env-add-secret")
        world.runner.on("vercel inspect dpl_again --json", World.recorded("inspect-broken", "dpl_broken", as: "dpl_again"))
        world.runner.on("vercel inspect dpl_again --logs --json", Recorded.result("inspect-broken-logs"))
        let outcome = try await world.call(.envSet) { $0.name = "API_TOKEN"; $0.from = "TIDEWATER_API_TOKEN" }
        XCTAssertEqual(outcome.made, [VercelMade(.env, "API_TOKEN")])
        XCTAssertEqual(outcome.expected.count, 2)
        XCTAssertEqual(outcome.problems.map(\.kind), ["failed"])
    }

    // MARK: redeploy

    func testRedeployBuildsWhatProductionServesAgainAndWatchesIt() async throws {
        let world = envWorld()
        world.runner.recorded("inspect-fixed")
        world.runner.on("vercel redeploy dpl_fixed --no-wait --json", Recorded.result("redeploy"))
        world.live()
        let outcome = try await world.call(.redeploy, moment: .test)
        XCTAssertEqual(outcome.facts.did, "redeployed")
        XCTAssertEqual(outcome.facts.deployment?.id, "dpl_again")
        XCTAssertEqual(outcome.expected, [VercelExpected(.deployment, "production")])
        XCTAssertEqual(outcome.made, [VercelMade(.deployment, "production")])
        XCTAssertEqual(outcome.notes.first, "dpl_fixed was built again as dpl_again (production).")
        XCTAssertEqual(outcome.facts.live?.status, 200)
        XCTAssertTrue(outcome.paths.isEmpty, "no file is written")
    }

    func testRedeployOfANamedPreviewStaysAPreviewUnlessTheCallSaysProduction() async throws {
        let world = envWorld()
        world.runner.recorded("inspect-feature")
        world.runner.on("vercel redeploy dpl_feature --no-wait --json", World.recorded("redeploy", "dpl_again", as: "dpl_next"))
        world.runner.on("vercel inspect dpl_next --json", World.recorded("inspect-feature", "dpl_feature", as: "dpl_next"))
        world.live(at: "https://tidewater-site-next-tidewater.vercel.app")
        let outcome = try await world.call(.redeploy) { $0.deployment = "dpl_feature" }
        XCTAssertEqual(outcome.made, [VercelMade(.deployment, "preview")])
        world.runner.on("vercel redeploy dpl_feature --environment production --no-wait --json", Recorded.result("redeploy"))
        world.live()
        let production = try await world.call(.redeploy) { $0.deployment = "dpl_feature"; $0.production = true }
        XCTAssertEqual(production.expected, [VercelExpected(.deployment, "production")])
        XCTAssertEqual(production.made, [VercelMade(.deployment, "production")])
    }

    func testARedeployThatFailsIsExpectedAndNotMade() async throws {
        let world = envWorld()
        world.runner.recorded("inspect-fixed")
        world.runner.on("vercel redeploy dpl_fixed --no-wait --json", Recorded.result("redeploy"))
        world.runner.on("vercel inspect dpl_again --json", World.recorded("inspect-broken", "dpl_broken", as: "dpl_again"))
        world.runner.on("vercel inspect dpl_again --logs --json", Recorded.result("inspect-broken-logs"))
        let outcome = try await world.call(.redeploy)
        XCTAssertEqual(outcome.expected, [VercelExpected(.deployment, "production")])
        XCTAssertTrue(outcome.made.isEmpty)
        XCTAssertEqual(outcome.problems.map(\.kind), ["failed"])
        XCTAssertNotNil(outcome.facts.log)
    }

    func testRedeployWithNothingInProductionIsRefused() async {
        let world = World()
        world.link()
        world.runner.on("vercel ls tidewater-site --json --limit 1 --environment production", Recorded.result("ls-empty"))
        guard case .call(let reasons)? = await world.refusal(.redeploy) else { return XCTFail("not a call refusal") }
        XCTAssertTrue(reasons[0].contains("no production deployment to build again"), reasons[0])
    }

    // MARK: retrigger

    /// A pushed head that made no deployment, in a folder whose git answers the empty commit and its push.
    func stuck() -> World {
        let world = World()
        world.link()
        world.git(head: Self.unpushedHead)
        world.runner.on(World.listed(Self.unpushedHead), Recorded.result("ls-none"))
        world.runner.git("commit-tree \(Self.unpushedHead)^{tree} -p \(Self.unpushedHead) -m Trigger a deployment", Self.empty)
        world.runner.git("update-ref -m vercel: retrigger refs/heads/main \(Self.empty) \(Self.unpushedHead)")
        world.runner.git("push origin refs/heads/main:refs/heads/main")
        world.runner.git("ls-remote origin refs/heads/main", "\(Self.empty)\trefs/heads/main")
        return world
    }

    func testRetriggerPushesAnEmptyCommitAndWatchesItsDeployment() async throws {
        let world = stuck()
        world.runner.on(World.listed(Self.empty), World.listing(commit: World.fixed, as: Self.empty))
        world.runner.recorded("inspect-fixed")
        world.live()
        let outcome = try await world.call(.retrigger, moment: .test)
        XCTAssertEqual(outcome.facts.did, "retriggered")
        XCTAssertEqual(outcome.facts.commit, Self.empty)
        XCTAssertEqual(outcome.expected, [VercelExpected(.commit, "main"), VercelExpected(.deployment, "production")])
        XCTAssertEqual(outcome.made, [VercelMade(.commit, "main"), VercelMade(.deployment, "production")])
        XCTAssertEqual(outcome.facts.deployment?.state, "READY")
        XCTAssertTrue(outcome.notes[0].contains("what is staged and edited in the folder is as it was"), outcome.notes[0])
        let git = world.runner.labels.filter { $0.hasPrefix("git ") }
        XCTAssertFalse(git.contains { $0.hasPrefix("git commit ") || $0.hasPrefix("git add") }, "the commit is made beside the index: nothing staged is swept in")
        XCTAssertTrue(git.contains("git push origin refs/heads/main:refs/heads/main"), "the branch the folder is on, and nothing else")
        XCTAssertTrue(world.runner.unanswered.isEmpty, "\(world.runner.unanswered)")
    }

    func testRetriggerIsRefusedWhenTheHeadAlreadyHasADeployment() async {
        let world = World()
        world.link()
        world.git()
        world.runner.recorded("ls-commit")
        guard case .call(let reasons)? = await world.refusal(.retrigger) else { return XCTFail("not a call refusal") }
        XCTAssertTrue(reasons[0].contains("already has a deployment (dpl_fixed, READY)") && reasons[0].contains("`redeploy`"), reasons[0])
        XCTAssertFalse(world.runner.labels.contains { $0.hasPrefix("git commit-tree") || $0.hasPrefix("git push") }, "nothing was committed or pushed")
    }

    func testRetriggerIsRefusedWhenTheHeadWasNeverPushed() async {
        let world = World()
        world.link()
        world.git(head: Self.unpushedHead, pushed: false)
        world.runner.on(World.listed(Self.unpushedHead), Recorded.result("ls-none"))
        guard case .call(let reasons)? = await world.refusal(.retrigger) else { return XCTFail("not a call refusal") }
        XCTAssertTrue(reasons[0].contains("a plain push is what makes its deployment"), reasons[0])
        XCTAssertFalse(world.runner.labels.contains { $0.hasPrefix("git commit-tree") })
    }

    func testAPushThatIsRefusedTakesTheEmptyCommitBack() async {
        let world = stuck()
        world.runner.on("git push origin refs/heads/main:refs/heads/main", CommandResult(status: 128, stderr: "fatal: could not read from remote repository\n"))
        world.runner.git("update-ref -m vercel: retrigger taken back refs/heads/main \(Self.unpushedHead) \(Self.empty)")
        guard case .reach(let reason)? = await world.refusal(.retrigger) else { return XCTFail("not a reach refusal") }
        XCTAssertTrue(reason.contains("could not read from remote repository") && reason.contains("taken back"), reason)
        XCTAssertTrue(world.runner.labels.contains("git update-ref -m vercel: retrigger taken back refs/heads/main \(Self.unpushedHead) \(Self.empty)"), "the branch is put where it was")
    }

    func testRetriggerOnNoBranchIsRefused() async {
        let world = World()
        world.link()
        world.runner.git("rev-parse HEAD", Self.unpushedHead)
        world.runner.git("symbolic-ref --short -q HEAD", status: 1)
        guard case .call(let reasons)? = await world.refusal(.retrigger) else { return XCTFail("not a call refusal") }
        XCTAssertTrue(reasons[0].contains("check a branch out first"), reasons[0])
    }

    func testAnEmptyCommitThatMakesNoDeploymentEitherSaysWhereToLook() async throws {
        let world = stuck()
        world.runner.on(World.listed(Self.empty), Recorded.result("ls-none"))
        let outcome = try await world.call(.retrigger)
        XCTAssertEqual(outcome.made, [VercelMade(.commit, "main")], "the push landed; the deployment did not come")
        XCTAssertEqual(outcome.problems.map(\.kind), ["no-deployment"])
        XCTAssertTrue(outcome.problems[0].text.contains("is not building pushes to tidewater/tidewater-site"), outcome.problems[0].text)
    }

    // MARK: deploy

    func testDeployOfAFolderWithNoLinkIsRefusedBeforeTheCLICanMakeAProject() async {
        let world = World()
        guard case .call(let reasons)? = await world.refusal(.deploy) else { return XCTFail("not a call refusal") }
        XCTAssertTrue(reasons[0].contains("`link` it first"), reasons[0])
        XCTAssertEqual(world.runner.vercel, ["vercel whoami --json"])
    }

    func testDeploySendsAPreviewAndWatchesIt() async throws {
        let world = World()
        world.link()
        world.runner.recorded("project", "deploy", "inspect-preview")
        world.live(at: "https://tidewater-site-preview-tidewater.vercel.app")
        let outcome = try await world.call(.deploy, moment: .craft)
        XCTAssertTrue(world.runner.vercel.contains("vercel deploy --yes --no-wait --json"), "no `--prod`")
        XCTAssertEqual(outcome.facts.did, "deployed")
        XCTAssertEqual(outcome.facts.deployment?.id, "dpl_preview")
        XCTAssertEqual(outcome.facts.deployment?.target, "preview")
        XCTAssertEqual(outcome.expected, [VercelExpected(.deployment, "preview")])
        XCTAssertEqual(outcome.made, [VercelMade(.deployment, "preview")])
        XCTAssertEqual(outcome.facts.live?.address, "https://tidewater-site-preview-tidewater.vercel.app")
        XCTAssertTrue(outcome.problems.isEmpty, "\(outcome.problems)")
    }

    func testDeployGoesToProductionOnlyWhenTheCallSaysSo() async throws {
        let world = World()
        world.link()
        world.runner.on("vercel deploy --yes --prod --no-wait --json", Recorded.result("deploy"))
        world.runner.on("vercel inspect dpl_preview --json", World.recorded("inspect-promoted", "dpl_promoted", as: "dpl_preview"))
        world.live()
        let outcome = try await world.call(.deploy) { $0.production = true }
        XCTAssertEqual(outcome.expected, [VercelExpected(.deployment, "production")])
        XCTAssertEqual(outcome.made, [VercelMade(.deployment, "production")])
        XCTAssertFalse(world.runner.vercel.contains("vercel deploy --yes --no-wait --json"))
    }

    func testAPreviewOfAProjectWithNoProductionDeploymentIsRefusedBeforeTheCLIRuns() async {
        let world = World()
        world.link()
        world.runner.recorded("project-empty")
        guard case .call(let reasons)? = await world.refusal(.deploy, moment: .craft) else { return XCTFail("not a call refusal") }
        XCTAssertTrue(reasons[0].contains("first deployment to production"), reasons[0])
        XCTAssertTrue(reasons[0].contains("`production: true`"), reasons[0])
        XCTAssertFalse(world.runner.vercel.contains { $0.hasPrefix("vercel deploy") }, "nothing was sent")
    }

    func testADeploymentThatVercelMadeProductionIsSaidAsAProblem() async throws {
        let world = World()
        world.link()
        world.runner.recorded("project", "deploy")
        world.runner.on("vercel inspect dpl_preview --json", World.recorded("inspect-promoted", "dpl_promoted", as: "dpl_preview"))
        world.live()
        let outcome = try await world.call(.deploy)
        XCTAssertEqual(outcome.expected, [VercelExpected(.deployment, "preview")])
        XCTAssertEqual(outcome.made, [VercelMade(.deployment, "production")], "what it is, not what was asked")
        XCTAssertEqual(outcome.problems.map(\.kind), ["target"])
        XCTAssertTrue(outcome.problems[0].text.contains("a project's first deployment goes to production"), outcome.problems[0].text)
    }

    func testDeployToAnotherProjectThanTheLinkIsRefused() async {
        let world = World()
        world.link()
        guard case .call(let reasons)? = await world.refusal(.deploy, { $0.project = "tidewater-blog"; $0.team = "tidewater" }) else { return XCTFail("not a call refusal") }
        XCTAssertTrue(reasons[0].contains("linked to `tidewater-site` and the call names `tidewater-blog`"), reasons[0])
    }

    // MARK: promote, rollback, alias, env-rm: only on the person's own words

    func testPromoteOfAPreviewBuildsProductionFromItAndReadsBackWhatProductionServes() async throws {
        let world = World()
        world.link()
        world.runner.recorded("inspect-preview", "promote", "inspect-promoted")
        world.runner.on("vercel api /v9/projects/tidewater-site --raw", Recorded.result("project-promoted"))
        world.live()
        let outcome = try await world.call(.promote, moment: .craft, ask: "Looks good. Promote the preview to production.") { $0.deployment = "dpl_preview" }
        XCTAssertTrue(world.runner.vercel.contains("vercel promote dpl_preview --yes --json"))
        XCTAssertEqual(outcome.facts.did, "promoted")
        XCTAssertEqual(outcome.facts.deployment?.id, "dpl_promoted")
        XCTAssertEqual(outcome.expected, [VercelExpected(.deployment, "production")])
        XCTAssertEqual(outcome.made, [VercelMade(.deployment, "production")])
        XCTAssertEqual(outcome.notes.first, "Production of tidewater-site now serves dpl_promoted, built from dpl_preview.")
        XCTAssertEqual(outcome.facts.live?.status, 200)
    }

    func testAPromotionProductionDoesNotServeIsAProblem() async throws {
        let world = World()
        world.link()
        world.runner.recorded("inspect-preview", "promote", "inspect-promoted", "project")
        world.live()
        let outcome = try await world.call(.promote, ask: "promote it") { $0.deployment = "dpl_preview" }
        XCTAssertTrue(outcome.made.isEmpty)
        XCTAssertEqual(outcome.problems.map(\.kind), ["read-back"])
        XCTAssertTrue(outcome.problems[0].text.contains("serves dpl_fixed, not dpl_promoted"), outcome.problems[0].text)
    }

    func testADeploymentThatIsNotReadyCannotBePromoted() async {
        let world = World()
        world.link()
        world.runner.recorded("inspect-broken")
        guard case .call(let reasons)? = await world.refusal(.promote, ask: "promote it", { $0.deployment = "dpl_broken" }) else { return XCTFail("not a call refusal") }
        XCTAssertTrue(reasons[0].contains("dpl_broken is error: only a ready deployment can be promoted"), reasons[0])
        XCTAssertFalse(world.runner.vercel.contains { $0.hasPrefix("vercel promote") })
    }

    func testRollbackPointsProductionAtAnEarlierDeployment() async throws {
        let world = World()
        world.link()
        world.runner.on("vercel inspect dpl_fixed --json", Recorded.result("inspect-rolled-back"))
        world.runner.recorded("rollback")
        world.runner.on("vercel api /v9/projects/tidewater-site --raw", Recorded.result("project-rolled-back"))
        world.live()
        let outcome = try await world.call(.rollback, ask: "The promoted one is wrong, roll back to dpl_fixed.") { $0.deployment = "dpl_fixed" }
        XCTAssertEqual(outcome.facts.did, "rolled-back")
        XCTAssertEqual(outcome.made, [VercelMade(.deployment, "production")])
        XCTAssertEqual(outcome.notes.first, "Production of tidewater-site now serves dpl_fixed.")
    }

    func testAliasPointsADomainAndReadsItBack() async throws {
        let world = World()
        world.link()
        world.runner.recorded("inspect-fixed", "alias-set", "inspect-alias")
        let outcome = try await world.call(.alias, ask: "point www.tidewater-site.example at the fixed deployment") {
            $0.domain = "www.tidewater-site.example"; $0.deployment = "dpl_fixed"
        }
        XCTAssertEqual(outcome.facts.did, "aliased")
        XCTAssertEqual(outcome.expected, [VercelExpected(.alias, "www.tidewater-site.example")])
        XCTAssertEqual(outcome.made, [VercelMade(.alias, "www.tidewater-site.example")])
        XCTAssertTrue(outcome.facts.deployment!.aliases!.contains("https://www.tidewater-site.example"))
    }

    func testEnvRmRemovesByTheVariablesOwnNameAndReadsBack() async throws {
        let world = World()
        world.link()
        world.runner.inTurn("vercel env ls --json --project tidewater-site", "env-ls-after", "env-ls-removed")
        world.runner.recorded("env-rm")
        let outcome = try await world.call(.envRm, moment: .craft, ask: "remove API_TOKEN from the Vercel project, we no longer use it") { $0.name = "API_TOKEN" }
        let remove = try XCTUnwrap(world.runner.commands.first { $0.label.hasPrefix("vercel env rm") })
        XCTAssertEqual(remove.label, "vercel env rm API_TOKEN --confirm-name API_TOKEN --json --project tidewater-site")
        XCTAssertFalse(remove.arguments.contains("--yes"), "the CLI takes only the name itself as approval")
        XCTAssertEqual(outcome.facts.did, "removed")
        XCTAssertEqual(outcome.made, [VercelMade(.env, "API_TOKEN", state: .removed)])
        XCTAssertEqual(outcome.facts.envs?.map(\.name), ["NEXT_PUBLIC_API_URL", "NEXT_PUBLIC_SITE_NAME"])
    }

    func testEnvRmOfAVariableThatIsNotThereListsTheOnesThatAre() async {
        let world = World()
        world.link()
        world.runner.recorded("env-ls")
        guard case .call(let reasons)? = await world.refusal(.envRm, ask: "delete OLD_KEY", { $0.name = "OLD_KEY" }) else { return XCTFail("not a call refusal") }
        XCTAssertTrue(reasons[0].contains("no variable `OLD_KEY`. Its variables: `NEXT_PUBLIC_API_URL`"), reasons[0])
        XCTAssertFalse(world.runner.vercel.contains { $0.hasPrefix("vercel env rm") })
    }
}
