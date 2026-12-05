import XCTest
@testable import VercelCore

/// Which team and project a call goes to, in its fixed order, and that two candidates are listed and never guessed.
final class RoutingTests: XCTestCase {
    /// The team's projects, by the team a call is scoped to.
    func projects(_ world: World, quill: String = "projects-quill") {
        world.runner.on("vercel api /v9/projects?limit=100 --raw") { command in
            Recorded.result(command.arguments.contains("quill-press") ? quill : "projects")
        }
    }

    func testTheCallsOwnTeamAndProjectComeFirst() async throws {
        let world = World()
        world.link()
        world.runner.on("vercel env ls --json --project tidewater-docs", Recorded.result("env-ls"))
        let outcome = try await world.call(.env) { $0.project = "tidewater-docs"; $0.team = "quill-press" }
        XCTAssertEqual(outcome.facts.team, "quill-press")
        XCTAssertEqual(outcome.facts.project, "tidewater-docs")
        XCTAssertEqual(outcome.facts.route, "the call names it")
        XCTAssertEqual(Array(world.runner.commands.last!.arguments.suffix(2)), ["--scope", "quill-press"], "over the folder's own link")
        XCTAssertFalse(FileManager.default.fileExists(atPath: world.support.appendingPathComponent("routes.json").path), "a look at another project is not this folder's route")
    }

    func testATeamThePersonIsNotInIsRefusedWithTheirTeams() async {
        let world = World()
        guard case .call(let reasons)? = await world.refusal(.env, { $0.project = "tidewater-site"; $0.team = "harbor" }) else { return XCTFail("not a call refusal") }
        XCTAssertTrue(reasons[0].contains("`tidewater`, `quill-press`"), reasons[0])
    }

    func testATeamCanBeSaidByItsId() async throws {
        let world = World()
        world.runner.recorded("env-ls")
        let outcome = try await world.call(.env) { $0.project = "tidewater-site"; $0.team = "team_tidewater" }
        XCTAssertEqual(outcome.facts.team, "tidewater")
    }

    func testAProjectNamedWithoutATeamIsLookedForInEachTeam() async throws {
        let world = World()
        world.runner.on("vercel api /v9/projects/tidewater-site --raw") { command in
            Recorded.result(command.arguments.contains("quill-press") ? "project-missing" : "project")
        }
        world.runner.recorded("env-ls")
        let outcome = try await world.call(.env) { $0.project = "tidewater-site" }
        XCTAssertEqual(outcome.facts.team, "tidewater")
    }

    func testAProjectInTwoTeamsIsRefusedWithBoth() async {
        let world = World()
        world.runner.recorded("project")
        guard case .call(let reasons)? = await world.refusal(.env, { $0.project = "tidewater-site" }) else { return XCTFail("not a call refusal") }
        XCTAssertTrue(reasons[0].contains("2 teams have a project `tidewater-site`: `tidewater`, `quill-press`"), reasons[0])
        XCTAssertTrue(reasons[0].contains("Say which in `team`"), reasons[0])
    }

    func testAProjectInNoTeamIsRefused() async {
        let world = World()
        world.runner.recorded("project-missing")
        guard case .call(let reasons)? = await world.refusal(.env, { $0.project = "tidewater-blog" }) else { return XCTFail("not a call refusal") }
        XCTAssertTrue(reasons[0].contains("No team of mara has a project `tidewater-blog`"), reasons[0])
    }

    func testTheFoldersOwnLinkComesNext() async throws {
        let world = World()
        world.link()
        world.runner.recorded("env-ls")
        let outcome = try await world.call(.env)
        XCTAssertEqual(outcome.facts.team, "tidewater", "the link's team id, said by its slug")
        XCTAssertEqual(outcome.facts.project, "tidewater-site")
        XCTAssertEqual(outcome.facts.route, "the folder's own link (.vercel/project.json)")
        XCTAssertEqual(world.runner.vercel, ["vercel whoami --json", "vercel env ls --json --project tidewater-site"], "nothing is asked to route a linked folder")
        XCTAssertEqual(Routes.read(world.support.path).folders[world.folder.path]?.project, "tidewater-site", "and the route is kept")
    }

    func testThenTheRouteKeptForTheFolder() async throws {
        let world = World()
        Routes.keep(folder: world.folder.path, team: "quill-press", project: "quill-notes", in: world.support.path, at: Date(timeIntervalSince1970: 1_800_000_000))
        world.runner.on("vercel env ls --json --project quill-notes", Recorded.result("env-ls"))
        let outcome = try await world.call(.env)
        XCTAssertEqual(outcome.facts.team, "quill-press")
        XCTAssertEqual(outcome.facts.project, "quill-notes")
        XCTAssertEqual(outcome.facts.route, "the route kept for this folder")
        XCTAssertEqual(world.runner.vercel.count, 2, "nothing is asked to route a folder routed before")
    }

    func testTheRoutesFileIsTheAgentsOwnAndHoldsNamesOnly() throws {
        let world = World()
        Routes.keep(folder: world.folder.path, team: "tidewater", project: "tidewater-site", in: world.support.path, at: Date(timeIntervalSince1970: 1_800_000_000))
        let text = try String(contentsOf: world.support.appendingPathComponent("routes.json"), encoding: .utf8)
        let routes = try JSONDecoder().decode(Routes.self, from: Data(text.utf8))
        XCTAssertEqual(routes.format, "vercel-routes/1")
        XCTAssertEqual(routes.folders[world.folder.path], Routes.Kept(team: "tidewater", project: "tidewater-site", at: "2027-01-15T08:00:00Z"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: world.folder.appendingPathComponent("routes.json").path), "nothing is written into the project")
        Routes.keep(folder: nil, team: "tidewater", project: "x", in: world.support.path, at: Date())
        XCTAssertEqual(Routes.read(world.support.path).folders.count, 1, "a call with no folder keeps nothing")
        XCTAssertEqual(Routes.read(nil), Routes())
    }

    func testThenTheProjectWhoseRepositoryIsTheFoldersRemote() async throws {
        let world = World()
        world.git(remote: "git@github.com:tidewater/tidewater-site.git")
        projects(world)
        world.runner.recorded("env-ls")
        let outcome = try await world.call(.env)
        XCTAssertEqual(outcome.facts.team, "tidewater")
        XCTAssertEqual(outcome.facts.project, "tidewater-site")
        XCTAssertEqual(outcome.facts.route, "its repository is this folder's remote (tidewater/tidewater-site)")
        XCTAssertEqual(world.runner.vercel.filter { $0.contains("/v9/projects?") }.count, 2, "each team is asked once")
        _ = try await world.call(.env)
        XCTAssertEqual(world.runner.vercel.filter { $0.contains("/v9/projects?") }.count, 2, "the route was kept: the second call asks nobody")
    }

    func testTwoProjectsOnOneRepositoryAreListedNeverGuessed() async {
        let world = World()
        world.git()
        projects(world, quill: "projects")
        guard case .call(let reasons)? = await world.refusal(.env) else { return XCTFail("not a call refusal") }
        XCTAssertTrue(reasons[0].contains("2 projects are connected to this folder's repository (tidewater/tidewater-site)"), reasons[0])
        XCTAssertTrue(reasons[0].contains("`tidewater/tidewater-site`, `quill-press/tidewater-site`"), reasons[0])
        XCTAssertTrue(reasons[0].contains("Say which in `project`"), reasons[0])
        XCTAssertFalse(FileManager.default.fileExists(atPath: world.support.appendingPathComponent("routes.json").path), "no route is kept from a refusal")
    }

    func testNothingKnownIsACallRefusalThatNamesTheWaysOut() async {
        let world = World()
        world.git(remote: "https://github.com/tidewater/harbor-tools.git")
        projects(world)
        guard case .call(let reasons)? = await world.refusal(.env) else { return XCTFail("not a call refusal") }
        XCTAssertTrue(reasons[0].contains("No Vercel project is known for this folder"), reasons[0])
        XCTAssertTrue(reasons[0].contains("Name it in `project`") && reasons[0].contains("`link` the folder"), reasons[0])
    }

    func testAFolderThatIsNoSiteIsStillAnsweredWhereItStands() async throws {
        let world = World()
        world.git(remote: nil)
        let outcome = try await world.call(.status)
        XCTAssertNil(outcome.facts.project)
        XCTAssertEqual(outcome.facts.linked, false)
        XCTAssertEqual(outcome.facts.teams, ["tidewater", "quill-press"])
        XCTAssertTrue(outcome.notes[0].contains("No Vercel project is known for this folder"), outcome.notes[0])
        XCTAssertEqual(world.runner.vercel, ["vercel whoami --json"])
    }

    func testARemoteIsReadAsItsHostOwnerAndName() {
        let https = GitRemote(address: "https://github.com/tidewater/tidewater-site.git")
        XCTAssertEqual([https?.kind, https?.owner, https?.name], ["github", "tidewater", "tidewater-site"])
        XCTAssertEqual(GitRemote(address: "git@github.com:tidewater/tidewater-site.git"), https)
        XCTAssertEqual(GitRemote(address: "ssh://git@github.com/tidewater/tidewater-site"), https)
        let lab = GitRemote(address: "https://gitlab.com/tidewater/web/site.git")
        XCTAssertEqual([lab?.kind, lab?.owner, lab?.name], ["gitlab", "tidewater/web", "site"])
        XCTAssertEqual(https?.commitKey, "githubCommitSha")
        XCTAssertEqual(lab?.commitKey, "gitlabCommitSha")
        XCTAssertNil(GitRemote(address: "/Users/mara/bare.git".replacingOccurrences(of: "/Users/mara/", with: "")))
    }

    func testAProjectIsConnectedByHostOwnerAndNameWhateverTheirCase() throws {
        let project = try XCTUnwrap(CLIText.decode(ProjectRecord.self, from: Recorded.file("project").stdout))
        XCTAssertTrue(Router.connected(project, to: try XCTUnwrap(GitRemote(address: "git@github.com:Tidewater/Tidewater-Site.git"))))
        XCTAssertFalse(Router.connected(project, to: try XCTUnwrap(GitRemote(address: "https://gitlab.com/tidewater/tidewater-site.git"))), "the same name on another host is another repository")
        XCTAssertFalse(Router.connected(project, to: try XCTUnwrap(GitRemote(address: "https://github.com/mara/tidewater-site.git"))))
    }
}
