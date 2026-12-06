import Foundation

/// Vercel's own CLI, run for one answer at a time. It is `vercel` when that is on the PATH and `npx --yes vercel@latest`
/// otherwise, always with `--non-interactive` and `--no-color`, `--scope` when the team is known, its standard input
/// closed, and a time limit. It runs on the CLI's own login, or on the token the host holds for the agent, which rides
/// each call's environment as `VERCEL_TOKEN` and nowhere else: nothing here reads, prints or passes it as a word.
public struct VercelCLI: Sendable {
    public let runner: any CommandRunning
    public let finder: ToolFinder
    /// The folder commands run in: the host's.
    public let directory: String?
    /// The time one CLI call may take before it is ended and refused as out of reach.
    public let seconds: Double
    /// The token the host holds for the agent, when it holds one: in every call's environment, never in its words.
    public let token: HeldSecret?

    public init(runner: any CommandRunning, finder: ToolFinder, directory: String?, seconds: Double = 120, token: HeldSecret? = nil) {
        self.runner = runner; self.finder = finder; self.directory = directory; self.seconds = seconds; self.token = token
    }

    /// The name the CLI reads a token by, from its environment: the secret the agent may ask its host for.
    public static let tokenName = "VERCEL_TOKEN"
    /// Where a person makes a token.
    public static let tokenPage = "https://vercel.com/account/tokens"

    public static let install = "Vercel's CLI is not on this Mac and neither is npx, so it cannot be run: install Node.js (`brew install node`), then call `vercel` with {\"action\": \"setup\"} while the work is under way (it runs `npm i -g vercel`) and `login` to sign it in; or run `npm i -g vercel` and `vercel login` in a terminal."

    /// The tool as it is started (its path, the words before the command) and as a person types it.
    public func tool() throws -> (executable: String, prefix: [String], typed: String) {
        if let vercel = finder.find("vercel") { return (vercel, [], "vercel") }
        if let npx = finder.find("npx") { return (npx, ["--yes", "vercel@latest"], "npx --yes vercel@latest") }
        throw VercelError.device(Self.install)
    }

    /// One CLI call. `input` is the only place a secret may travel: it is written to the CLI's standard input.
    public func run(_ words: [String], scope: String? = nil, input: String? = nil, seconds limit: Double? = nil) async throws -> CommandResult {
        let tool = try tool()
        var arguments = tool.prefix + words + ["--non-interactive", "--no-color"]
        if let scope { arguments += ["--scope", scope] }
        let label = "vercel " + words.joined(separator: " ")
        let seconds = limit ?? seconds
        let result = await runner.run(Command(label: label, executable: tool.executable, arguments: arguments, directory: directory, input: input,
                                              secrets: token.map { [$0] } ?? [], seconds: seconds))
        if result.timedOut {
            throw VercelError.reach("`\(label)` gave no answer in \(Int(seconds)) seconds and was ended: Vercel or the network is out of reach. Try again in a minute.")
        }
        return result
    }

    func failure(_ result: CommandResult, _ words: [String]) -> VercelError {
        CLIFailure.error(result, label: "vercel " + words.joined(separator: " "), tool: typed, token: token != nil)
    }

    /// The tool as a person types it.
    var typed: String { (try? tool().typed) ?? "vercel" }

    /// The refusal for nobody signed in, as this call would say it.
    var signedOut: VercelError { CLIFailure.signedOut(tool: typed, token: token != nil) }

    /// A command whose answer is JSON on standard output. `evenFailed` reads the JSON of a command that exits 1 to say
    /// what it found (`inspect` of a failed deployment).
    func json<T: Decodable>(_ type: T.Type, _ words: [String], scope: String? = nil, input: String? = nil, seconds: Double? = nil,
                            evenFailed: Bool = false) async throws -> T {
        let result = try await run(words, scope: scope, input: input, seconds: seconds)
        if result.status == 0 || evenFailed, let value = CLIText.decode(T.self, from: result.stdout) { return value }
        if result.status == 0 {
            throw VercelError.call("`vercel \(words.joined(separator: " "))` answered something this agent cannot read. Check the CLI with `vercel --version` (this agent reads 68 and later) and update it: `setup` does, with `npm i -g vercel@latest`.")
        }
        throw failure(result, words)
    }
}

extension VercelCLI {
    func who() async throws -> WhoRecord {
        let words = ["whoami", "--json"]
        let result = try await run(words)
        guard let who = CLIText.decode(WhoRecord.self, from: result.stdout) else { throw failure(result, words) }
        if who.loggedIn == false || who.username == nil { throw signedOut }
        return who
    }

    /// Who is signed in; nil when nobody is. What else stands in the way is refused as `who()` refuses it.
    func signedIn() async throws -> WhoRecord? {
        do {
            return try await who()
        } catch let error as VercelError where error == signedOut {
            return nil
        }
    }

    /// A project's deployments, newest first. `meta` filters by what the git push wrote (`githubCommitSha=<sha>`); a
    /// domain in place of the project lists the project that serves it.
    func deployments(of project: String?, scope: String?, meta: String? = nil, production: Bool = false, limit: Int = 10) async throws -> [DeploymentRow] {
        var words = ["ls"] + (project.map { [$0] } ?? []) + ["--json", "--limit", String(limit)]
        if let meta { words += ["--meta", meta] }
        if production { words += ["--environment", "production"] }
        return try await json(DeploymentList.self, words, scope: scope).deployments
    }

    func inspect(_ deployment: String, scope: String?) async throws -> InspectRecord {
        try await json(InspectRecord.self, ["inspect", deployment, "--json"], scope: scope, evenFailed: true)
    }

    /// The deployment an id, an address or a domain names; nil when the team has none by it.
    func found(_ deployment: String, scope: String?) async throws -> InspectRecord? {
        let words = ["inspect", deployment, "--json"]
        let result = try await run(words, scope: scope)
        if let record = CLIText.decode(InspectRecord.self, from: result.stdout) { return record }
        let message = CLIFailure.said(result).message.lowercased()
        if message.contains("can't find the deployment") || message.contains("not found") || message.contains("is not valid") { return nil }
        throw failure(result, words)
    }

    func buildLog(_ deployment: String, scope: String?) async throws -> [LogEvent] {
        try await json([LogEvent].self, ["inspect", deployment, "--logs", "--json"], scope: scope, evenFailed: true)
    }

    /// The deployment's runtime errors: `logs` answers JSON Lines, one record a line, then a summary.
    func runtimeErrors(_ deployment: String, scope: String?, limit: Int) async throws -> [RuntimeLine.Record] {
        let words = ["logs", "--deployment", deployment, "--query", "level:error", "--limit", String(limit), "--json"]
        let result = try await run(words, scope: scope)
        guard result.status == 0 else { throw failure(result, words) }
        return result.stdout.components(separatedBy: "\n").compactMap { line in
            guard let read = try? JSONDecoder().decode(RuntimeLine.self, from: Data(line.utf8)), read.type == "log" else { return nil }
            return read.data
        }
    }

    func envs(of project: String, scope: String?) async throws -> [EnvRow] {
        try await json(EnvList.self, ["env", "ls", "--json", "--project", project], scope: scope).envs
    }

    /// PIN: THE VALUE RIDES STANDARD INPUT. `--value` would put it in the process list and in anything that echoes a
    /// command; the CLI reads the first chunk of its standard input instead.
    func envAdd(_ name: String, targets: [String], type: String, project: String, scope: String?, value: String) async throws -> EnvChanged {
        try await json(EnvChanged.self, ["env", "add", name, "--environment", targets.joined(separator: ","), "--type", type, "--force", "--yes", "--json",
                                         "--project", project], scope: scope, input: value)
    }

    /// PIN: `--confirm-name`, never `--yes`: the CLI takes only the variable's own name as approval of a removal.
    func envRemove(_ name: String, target: String?, project: String, scope: String?) async throws -> EnvChanged {
        try await json(EnvChanged.self, ["env", "rm", name] + (target.map { ["--environment", $0] } ?? []) + ["--confirm-name", name, "--json", "--project", project],
                       scope: scope)
    }

    func redeploy(_ deployment: String, production: Bool, scope: String?) async throws -> DeploymentChanged {
        try await json(DeploymentChanged.self, ["redeploy", deployment] + (production ? ["--environment", "production"] : []) + ["--no-wait", "--json"], scope: scope)
    }

    func link(project: String, scope: String) async throws -> LinkRecord {
        try await json(LinkRecord.self, ["link", "--yes", "--project", project, "--json"], scope: scope)
    }

    /// A deployment of the folder as it is. In non-interactive mode the CLI wraps its record in `{"status": "ok", …}`.
    func deploy(production: Bool, project: String?, scope: String?) async throws -> DeploymentChanged {
        let words = ["deploy", "--yes"] + (production ? ["--prod"] : []) + (project.map { ["--project", $0] } ?? []) + ["--no-wait", "--json"]
        let result = try await run(words, scope: scope, seconds: max(seconds, 300))
        guard result.status == 0 else { throw failure(result, words) }
        if let wrapped = CLIText.decode(DeploymentChanged.self, from: result.stdout), wrapped.deployment?.id != nil { return wrapped }
        if let bare = CLIText.decode(ShortDeployment.self, from: result.stdout), bare.id != nil { return DeploymentChanged(deployment: bare, outcome: "deployed") }
        throw failure(CommandResult(status: 1, stderr: "Error: `vercel deploy` printed no deployment"), words)
    }

    func point(_ verb: String, _ deployment: String, scope: String?) async throws -> DeploymentChanged {
        try await json(DeploymentChanged.self, [verb, deployment, "--yes", "--json"], scope: scope, seconds: max(seconds, 240))
    }

    func aliasSet(_ deployment: String, to domain: String, scope: String?) async throws {
        let words = ["alias", "set", deployment, domain]
        let result = try await run(words, scope: scope)
        guard result.status == 0 else { throw failure(result, words) }
    }

    /// The REST record of a project, with its connected repository and its production addresses; nil when the team has
    /// no such project.
    func project(_ nameOrId: String, scope: String?) async throws -> ProjectRecord? {
        let words = ["api", "/v9/projects/\(nameOrId)", "--raw"]
        let result = try await run(words, scope: scope)
        if result.status == 0, let project = CLIText.decode(ProjectRecord.self, from: result.stdout) { return project }
        if (result.stderr + result.stdout).contains("(404)") || CLIFailure.said(result).message.lowercased().contains("not found") { return nil }
        throw failure(result, words)
    }

    func projects(scope: String?, limit: Int = 100) async throws -> [ProjectRecord] {
        try await json(ProjectList.self, ["api", "/v9/projects?limit=\(limit)", "--raw"], scope: scope).projects
    }

    /// The REST record of one deployment: it carries the commit a git push wrote, which `inspect --json` leaves out.
    func record(of deployment: String, scope: String?) async throws -> DeploymentRow {
        try await json(DeploymentRow.self, ["api", "/v13/deployments/\(deployment)", "--raw"], scope: scope)
    }

    /// The domain as the team holds it; nil when it is not one of the team's.
    func domain(_ name: String, scope: String?) async throws -> DomainRecord? {
        let words = ["domains", "inspect", name, "--json"]
        let result = try await run(words, scope: scope)
        if result.status == 0, let domain = CLIText.decode(DomainRecord.self, from: result.stdout) { return domain }
        let said = CLIFailure.said(result)
        if said.reason == "domain_not_found" || said.message.lowercased().contains("not found") { return nil }
        throw failure(result, words)
    }
}

extension DeploymentChanged {
    init(deployment: ShortDeployment, outcome: String) { self.deployment = deployment; self.outcome = outcome; status = nil; message = nil }
}
