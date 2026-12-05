import XCTest
@testable import VercelCore

/// The looks, each over what the CLI was recorded answering.
final class LooksTests: XCTestCase {
    func linked() -> World {
        let world = World()
        world.link()
        world.git()
        return world
    }

    func testWhoamiSaysTheUserAndTheTeamsAndNothingOfTheLogin() async throws {
        let world = World()
        let outcome = try await world.call(.whoami)
        XCTAssertEqual(outcome.facts.user, "mara")
        XCTAssertEqual(outcome.facts.team, "tidewater")
        XCTAssertEqual(outcome.facts.teams, ["tidewater", "quill-press"])
        XCTAssertTrue(outcome.notes[0].contains("Signed in to Vercel as mara"), outcome.notes[0])
        XCTAssertFalse(outcome.everything.contains("example.invalid"), "not even the email")
        XCTAssertTrue(outcome.made.isEmpty && outcome.expected.isEmpty && outcome.paths.isEmpty)
    }

    func testStatusSaysTheLinkTheDeploymentsTheHeadAndTheLiveAddress() async throws {
        let world = linked()
        world.runner.recorded("project", "ls")
        world.http.on(World.live, 200)
        let outcome = try await world.call(.status)
        XCTAssertEqual(outcome.facts.repository, "tidewater/tidewater-site")
        XCTAssertEqual(outcome.facts.productionBranch, "main")
        XCTAssertEqual(outcome.facts.deployments?.map(\.id), ["dpl_fixed", "dpl_broken", "dpl_feature", "dpl_first"])
        XCTAssertEqual(outcome.facts.deployments?.map(\.state), ["READY", "ERROR", "READY", "READY"])
        XCTAssertEqual(outcome.facts.deployments?.map(\.target), ["production", "production", "preview", "production"], "a deployment with no target is a preview")
        XCTAssertEqual(outcome.facts.deployments?.first?.url, "https://tidewater-site-fixed-tidewater.vercel.app", "a bare host is given its scheme")
        XCTAssertEqual(outcome.facts.commit, World.fixed)
        XCTAssertEqual(outcome.facts.branch, "main")
        XCTAssertEqual(outcome.facts.pushed, true)
        XCTAssertEqual(outcome.facts.deployment?.id, "dpl_fixed")
        XCTAssertEqual(outcome.facts.deployment?.commit, World.fixed)
        XCTAssertEqual(outcome.facts.live, LiveFact(address: World.live, status: 200, error: nil, health: nil))
        XCTAssertEqual(world.http.asked, [World.live], "where a site stands is its address; the health route is the watch's")
        XCTAssertTrue(outcome.notes.contains("The head commit 4444444 has the deployment dpl_fixed (production): READY."), "\(outcome.notes)")
        XCTAssertTrue(outcome.problems.isEmpty)
        XCTAssertTrue(world.runner.unanswered.isEmpty, "\(world.runner.unanswered)")
    }

    func testStatusSaysWhenTheHeadHasNoDeployment() async throws {
        let unpushed = String(repeating: "9", count: 40)
        let world = World()
        world.link()
        world.git(head: unpushed, pushed: false)
        world.runner.recorded("project", "ls", "ls-none")
        world.http.on(World.live, 200)
        let outcome = try await world.call(.status)
        XCTAssertNil(outcome.facts.deployment)
        XCTAssertEqual(outcome.facts.pushed, false)
        XCTAssertTrue(outcome.notes.contains { $0.contains("The head commit 9999999 has no deployment: it is on no remote branch") }, "\(outcome.notes)")
    }

    func testStatusOfAProjectTheTeamDoesNotHaveListsWhatItHas() async {
        let world = World()
        world.link(project: "tidewater-blog")
        world.runner.recorded("project-missing", "projects")
        guard case .call(let reasons)? = await world.refusal(.status) else { return XCTFail("not a call refusal") }
        XCTAssertTrue(reasons[0].contains("Team `tidewater` has no project `tidewater-blog`. Its projects: `tidewater-site`"), reasons[0])
    }

    func testRouteSaysWhatAPlanNeeds() async throws {
        let world = World()
        world.link()
        world.git(head: World.feature, branch: "feature")
        world.runner.recorded("project", "env-ls-after")
        let outcome = try await world.call(.route)
        XCTAssertEqual(outcome.facts.envs?.map(\.name), ["NEXT_PUBLIC_API_URL", "API_TOKEN", "NEXT_PUBLIC_SITE_NAME"])
        XCTAssertEqual(outcome.facts.envs?.map(\.type), ["config", "secret", "config"])
        XCTAssertEqual(outcome.facts.envs?.first?.targets, ["production", "preview"])
        XCTAssertEqual(outcome.facts.pushDeploys, true)
        XCTAssertEqual(outcome.facts.branch, "feature")
        XCTAssertTrue(outcome.notes.contains { $0.contains("A push to `main` of tidewater/tidewater-site deploys to production") }, "\(outcome.notes)")
        XCTAssertTrue(outcome.notes.contains("This folder is on `feature`: a push from here makes a preview, not production."), "\(outcome.notes)")
        XCTAssertTrue(outcome.notes.last!.contains("only when the person's own request asks"), outcome.notes.last!)
        XCTAssertTrue(world.http.asked.isEmpty)
    }

    func testRouteOfAFolderWithNoProjectSaysHowAPlanStarts() async throws {
        let world = World()
        world.git(remote: nil)
        let outcome = try await world.call(.route)
        XCTAssertNil(outcome.facts.project)
        XCTAssertTrue(outcome.notes[0].contains("A plan links it first"), outcome.notes[0])
    }

    /// `env ls --json` carries the readable value of a Config variable. It must not reach an answer.
    func testEnvSaysNamesTypesAndTargetsAndNeverAValue() async throws {
        let world = linked()
        let listing = Recorded.file("env-ls-after").stdout.replacingOccurrences(of: "\"key\": \"NEXT_PUBLIC_API_URL\",", with: "\"key\": \"NEXT_PUBLIC_API_URL\",\n \"value\": \"https://api.tidewater.example/v7f3a\",")
        XCTAssertTrue(listing.contains("api.tidewater.example"), "the recording was given a value")
        world.runner.on("vercel env ls --json --project tidewater-site", CommandResult(stdout: listing))
        let outcome = try await world.call(.env)
        XCTAssertEqual(outcome.facts.envs?.count, 3)
        XCTAssertEqual(outcome.facts.envs?[1], EnvFact(name: "API_TOKEN", type: "secret", targets: ["production", "preview"], branch: nil))
        XCTAssertFalse(outcome.everything.contains("api.tidewater.example"), outcome.everything)
        XCTAssertFalse(world.notes.all.joined().contains("api.tidewater.example"))
        XCTAssertFalse(outcome.everything.contains("\"value\""), "there is no key for one")
    }

    func testInspectSaysStateCommitAndFunctionSizes() async throws {
        let world = linked()
        world.runner.recorded("ls-commit", "inspect-fixed")
        let outcome = try await world.call(.inspect)
        XCTAssertEqual(outcome.facts.deployment?.id, "dpl_fixed")
        XCTAssertEqual(outcome.facts.deployment?.state, "READY")
        XCTAssertEqual(outcome.facts.deployment?.commit, World.fixed)
        XCTAssertEqual(outcome.facts.deployment?.branch, "main")
        XCTAssertEqual(outcome.facts.deployment?.aliases, [World.live, "https://tidewater-site.example"])
        XCTAssertEqual(outcome.facts.functions, [FunctionFact(path: "api/health", bytes: 1_048_576, regions: ["iad1"])])
        XCTAssertTrue(outcome.notes.contains("1 function, 1.0 MB in all; the largest is api/health (1.0 MB)."), "\(outcome.notes)")
    }

    func testInspectOfANamedDeploymentReadsItsCommitFromItsRecord() async throws {
        let world = linked()
        world.runner.recorded("inspect-fixed", "deployment")
        let outcome = try await world.call(.inspect) { $0.deployment = "dpl_fixed" }
        XCTAssertEqual(outcome.facts.deployment?.commit, World.fixed, "`inspect --json` has no commit: the deployment's record has")
        XCTAssertEqual(world.runner.vercel, ["vercel whoami --json", "vercel inspect dpl_fixed --json", "vercel api /v13/deployments/dpl_fixed --raw"])
    }

    func testInspectOfACommitWithNoDeploymentIsRefused() async {
        let world = linked()
        world.runner.on(World.listed(World.first), World.listing(commit: "none"))
        world.runner.git("rev-parse --verify --quiet 1111111^{commit}", World.first)
        guard case .call(let reasons)? = await world.refusal(.inspect, { $0.commit = "1111111" }) else { return XCTFail("not a call refusal") }
        XCTAssertTrue(reasons[0].contains("No deployment of tidewater-site was built from `1111111`"), reasons[0])
    }

    func testLogsOfAFailedBuildAreTheEndOfItsBuildLog() async throws {
        let world = linked()
        world.runner.recorded("inspect-broken", "inspect-broken-logs")
        let outcome = try await world.call(.logs) { $0.deployment = "dpl_broken" }
        XCTAssertEqual(outcome.facts.deployment?.state, "ERROR")
        XCTAssertEqual(outcome.facts.deployment?.reason, "Error: Command \"npm run build\" exited with 1")
        XCTAssertEqual(outcome.facts.log?.suffix(2), ["Error: Unexpected token `{{` in public/index.html (12:4)", "Error: Command \"npm run build\" exited with 1"])
        XCTAssertEqual(outcome.facts.log?.count, 7)
        let short = try await world.call(.logs) { $0.deployment = "dpl_broken"; $0.limit = 2 }
        XCTAssertEqual(short.facts.log?.count, 2, "`limit` keeps the end")
    }

    func testLogsOfAReadyDeploymentAreItsRuntimeErrors() async throws {
        let world = linked()
        world.runner.recorded("inspect-again", "logs")
        let outcome = try await world.call(.logs) { $0.deployment = "dpl_again"; $0.limit = 5 }
        XCTAssertEqual(outcome.facts.log, ["error | GET /api/report 500 | Error: EROFS: read-only file system, open '/var/task/data/report.json'"])
        world.runner.recorded("inspect-feature", "logs-none")
        let quiet = try await world.call(.logs) { $0.deployment = "dpl_feature" }
        XCTAssertEqual(quiet.facts.log, [])
        XCTAssertTrue(quiet.notes[0].contains("has logged no runtime error"), quiet.notes[0])
    }

    func testListWithoutAProjectListsEveryTeamsProjects() async throws {
        let world = linked()
        world.runner.on("vercel api /v9/projects?limit=20 --raw") { Recorded.result($0.arguments.contains("quill-press") ? "projects-quill" : "projects") }
        let outcome = try await world.call(.list)
        XCTAssertEqual(outcome.facts.projects?.map(\.name), ["tidewater-site", "quill-notes"])
        XCTAssertEqual(outcome.facts.projects?.map(\.team), ["tidewater", "quill-press"])
        XCTAssertEqual(outcome.facts.projects?.first?.repository, "tidewater/tidewater-site")
        XCTAssertEqual(outcome.facts.projects?.first?.live, World.live)
        let one = try await world.call(.list) { $0.team = "quill-press" }
        XCTAssertEqual(one.facts.projects?.map(\.name), ["quill-notes"])
    }

    func testListWithAProjectListsItsDeployments() async throws {
        let world = linked()
        world.runner.on("vercel ls tidewater-site --json --limit 10", Recorded.result("ls"))
        world.runner.on("vercel ls tidewater-site --json --limit 1 --environment production", Recorded.result("ls-production"))
        let outcome = try await world.call(.list) { $0.project = "tidewater-site"; $0.team = "tidewater" }
        XCTAssertEqual(outcome.facts.deployments?.count, 4)
        let production = try await world.call(.list) { $0.project = "tidewater-site"; $0.team = "tidewater"; $0.production = true; $0.limit = 1 }
        XCTAssertEqual(production.facts.deployments?.map(\.id), ["dpl_fixed"])
    }

    func testUsageCountsDeploymentsAndFunctionSizesByProject() async throws {
        let world = linked()
        world.runner.on("vercel ls tidewater-site --json --limit 20", Recorded.result("ls"))
        world.runner.recorded("inspect-fixed")
        let outcome = try await world.call(.usage) { $0.project = "tidewater-site"; $0.team = "tidewater" }
        XCTAssertEqual(outcome.facts.usage, [UsageFact(project: "tidewater/tidewater-site", deployments: 4, ready: 3, failed: 1, production: 3, functions: 1,
                                                       functionBytes: 1_048_576, largest: FunctionFact(path: "api/health", bytes: 1_048_576, regions: ["iad1"]))])
        XCTAssertTrue(outcome.notes[0].contains("Vercel's bill is not read"), outcome.notes[0])
    }

    func testHostingOfADomainAsksTheTeamsAndTheOutside() async throws {
        let world = linked()
        world.runner.recorded("domain")
        world.http.on("https://tidewater-site.example", 200, server: "Vercel")
        let outcome = try await world.call(.hosting) { $0.domain = "https://Tidewater-Site.example/about" }
        XCTAssertEqual(outcome.facts.hosting?.subject, "tidewater-site.example")
        XCTAssertEqual(outcome.facts.hosting?.onVercel, true)
        XCTAssertEqual(outcome.facts.hosting?.team, "tidewater")
        XCTAssertEqual(outcome.facts.hosting?.project, "tidewater-site")
        XCTAssertEqual(outcome.facts.hosting?.server, "Vercel")
    }

    func testHostingOfADomainElsewhereSaysSo() async throws {
        let world = linked()
        world.runner.recorded("domain-missing", "inspect-domain-missing")
        world.http.on("https://elsewhere.example", 200, server: "nginx")
        let outcome = try await world.call(.hosting) { $0.domain = "elsewhere.example" }
        XCTAssertEqual(outcome.facts.hosting?.onVercel, false)
        XCTAssertTrue(outcome.facts.hosting!.why.contains("in none of mara's teams") && outcome.facts.hosting!.why.contains("its server says `nginx`"), outcome.facts.hosting!.why)
        XCTAssertEqual(world.runner.vercel.filter { $0.contains("elsewhere.example") }.count, 4, "both teams asked, as a domain and as an alias")
        world.http.on("https://elsewhere.example", 200, server: "Vercel")
        let others = try await world.call(.hosting) { $0.domain = "elsewhere.example" }
        XCTAssertEqual(others.facts.hosting?.onVercel, true, "on Vercel in somebody else's team: the outside says so")
        XCTAssertNil(others.facts.hosting?.team)
    }

    func testHostingOfTheFolderSaysHowItIsKnown() async throws {
        let outcome = try await linked().call(.hosting)
        XCTAssertEqual(outcome.facts.hosting?.onVercel, true)
        XCTAssertEqual(outcome.facts.hosting?.project, "tidewater-site")
        XCTAssertEqual(outcome.facts.hosting?.why, "tidewater-site goes to tidewater/tidewater-site: the folder's own link (.vercel/project.json).")
        let bare = World()
        bare.git(remote: nil)
        let none = try await bare.call(.hosting)
        XCTAssertEqual(none.facts.hosting?.onVercel, false)
    }
}
