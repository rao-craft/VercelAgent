import Foundation

/// One call, from what it asks to what it answers. Everything it touches comes in through a small door (the process
/// runner, the outside check, the clock, the environment, the start of a process that outlives the call), so the
/// whole of it runs in tests on recorded outputs and stand-ins.
///
/// The order is fixed:
/// 1. The action: the call's, else its moment's.
/// 2. What can be refused without asking Vercel anything: an acting call where nothing may change, a destructive one
///    the person's words do not ask for, a missing field.
/// 3. `setup` and `login`, which are about this Mac's CLI and run before anything asks who is signed in.
/// 4. `whoami`, on every other call: nothing else is run for somebody who is not signed in.
/// 5. The action, which routes itself to a team and a project, and for an act reads back what it did.
///
/// PIN: THE TOKEN IS NEVER SAID (2026-12-06). The token the host holds rides each CLI call's environment; every
/// sentence a call answers or refuses with has it said as `[secret VERCEL_TOKEN]`, here where every call passes.
public struct VercelRun: Sendable {
    public let runner: any CommandRunning
    public let http: any HTTPChecking
    public let clock: any VercelClock
    public let finder: ToolFinder
    /// The agent's own environment: where `from` finds a variable by its name.
    public let environment: [String: String]
    /// The token the host holds for the agent (`VERCEL_TOKEN`); nil when it holds none, and the CLI's own login is used.
    public let token: HeldSecret?
    /// Starts the CLI's sign-in so that it outlives the call.
    public let detacher: any Detaching
    public let note: @Sendable (String) -> Void
    /// The time one CLI call may take.
    public var callSeconds: Double = 120
    /// The seconds between two readings of a watch.
    public var poll: Double = 5
    /// How long `login` waits for the page a sign-in gives before it answers that it is starting.
    public var loginWait: Double = 45

    public init(runner: any CommandRunning, http: any HTTPChecking, clock: any VercelClock = SystemClock(), finder: ToolFinder = ToolFinder(),
                environment: [String: String] = ProcessInfo.processInfo.environment, token: HeldSecret? = nil, detacher: (any Detaching)? = nil,
                note: @escaping @Sendable (String) -> Void = { _ in }) {
        self.runner = runner; self.http = http; self.clock = clock; self.finder = finder; self.environment = environment
        self.token = token; self.detacher = detacher ?? ProcessDetacher(environment: environment); self.note = note
    }

    /// The real run: the CLI found on the PATH of `environment`, the network asked as it is.
    public static func live(environment: [String: String] = ProcessInfo.processInfo.environment, token: HeldSecret? = nil,
                            note: @escaping @Sendable (String) -> Void = { _ in }) -> VercelRun {
        VercelRun(runner: ProcessRunner(environment: environment), http: URLSessionChecker(), finder: ToolFinder(environment: environment),
                  environment: environment, token: token, note: note)
    }

    /// The CLI as this run calls it: in `directory`, on the host's token when it holds one.
    func cli(directory: String?) -> VercelCLI {
        VercelCLI(runner: runner, finder: finder, directory: directory, seconds: callSeconds, token: token)
    }

    public func run(_ request: VercelRequest) async throws -> VercelOutcome {
        guard let redactor = token?.redactor else { return try await perform(request) }
        do {
            return redactor.clean(try await perform(request))
        } catch let error as VercelError {
            throw redactor.clean(error)
        }
    }

    func perform(_ request: VercelRequest) async throws -> VercelOutcome {
        let action = request.resolved
        if let moment = request.moment, moment.quiet, action.acts {
            throw VercelError.call("`\(action.rawValue)` changes something, and \(moment.said), where this agent only looks. Nothing was done. Put it in the plan as a step: \"\(PlanStep.text(action, request))\", then make the call when the plan is carried out.")
        }
        let wrong = Fields.problems(action, request)
        if !wrong.isEmpty { throw VercelError.call(wrong) }
        if let refused = Words.refusal(for: action, ask: request.ask, name: request.name, domain: request.domain) { throw VercelError.call(refused) }
        if action == .setup { return try await CLISetup(run: self).perform() }
        let login = CLILogin(run: self, request: request)
        if action == .login { return try await login.perform() }
        let cli = cli(directory: request.directory)
        _ = try cli.tool()
        let who: Who
        do {
            who = Who(try await cli.who())
        } catch let error as VercelError where error == cli.signedOut {
            guard token == nil, let waiting = login.waiting() else { throw error }
            throw VercelError.reach(error.description + " " + waiting)
        }
        if token == nil { login.settle() }
        let work = VercelWork(run: self, request: request, action: action, cli: cli,
                              git: GitFolder(runner: runner, finder: finder, directory: request.directory), who: who)
        switch action {
        case .whoami: return work.whoami()
        case .status: return try await work.status()
        case .route: return try await work.route()
        case .watch: return try await work.watch()
        case .inspect: return try await work.inspect()
        case .logs: return try await work.logs()
        case .env: return try await work.env()
        case .list: return try await work.list()
        case .usage: return try await work.usage()
        case .hosting: return try await work.hosting()
        case .link: return try await work.link()
        case .envSet: return try await work.envSet()
        case .redeploy: return try await work.redeploy()
        case .retrigger: return try await work.retrigger()
        case .deploy: return try await work.deploy()
        case .promote, .rollback: return try await work.point()
        case .alias: return try await work.alias()
        case .envRm: return try await work.envRemove()
        case .setup, .login: return VercelOutcome(action)
        }
    }
}

/// What a call's fields must say before anything is run, each as a sentence with its fix.
enum Fields {
    static func problems(_ action: VercelAction, _ request: VercelRequest) -> [String] {
        var wrong: [String] = []
        if let limit = request.limit, !(1...100).contains(limit) { wrong.append("`limit` is \(limit): give 1 to 100.") }
        if let seconds = request.seconds, !(5...3600).contains(seconds) { wrong.append("`seconds` is \(Int(seconds)): give 5 to 3600.") }
        if let targets = request.targets {
            let unknown = targets.filter { !EnvRule.targets.contains($0) }
            if !unknown.isEmpty || targets.isEmpty {
                wrong.append("`targets` holds \(targets.isEmpty ? "nothing" : Router.list(unknown)): give one or more of `production`, `preview`, `development`.")
            }
        }
        switch action {
        case .envSet:
            if let name = request.name {
                if !EnvRule.isName(name) { wrong.append("`name` is `\(name)`, which is not a variable's name: letters, digits and underscores, not starting with a digit.") }
            } else {
                wrong.append("`env-set` needs `name`: the variable to set.")
            }
            if request.from == nil {
                wrong.append("`env-set` needs `from`: a file that holds the value (its `NAME=` line, or its whole text) or the name of an environment variable. A value never rides a call.")
            }
        case .envRm:
            if request.name == nil { wrong.append("`env-rm` needs `name`: the variable to remove.") }
        case .alias:
            if request.domain == nil { wrong.append("`alias` needs `domain`: the address to point.") }
            if request.deployment == nil { wrong.append("`alias` needs `deployment`: the deployment the domain is pointed at, by its id or address.") }
        case .rollback:
            if request.deployment == nil { wrong.append("`rollback` needs `deployment`: the earlier deployment to go back to (`list` with `project` shows them).") }
        case .link:
            if request.directory == nil { wrong.append("`link` links the host's folder, and this call came with none.") }
        case .deploy, .retrigger:
            if request.directory == nil { wrong.append("`\(action.rawValue)` works on the host's folder, and this call came with none.") }
        default: break
        }
        return wrong
    }
}

/// The plan step an acting call would be, for a call made where nothing may change.
enum PlanStep {
    static func text(_ action: VercelAction, _ request: VercelRequest) -> String {
        let call = "`vercel` with \(request.written(as: action))"
        let does: String
        switch action {
        case .link: does = "Link this folder to the Vercel project\(request.project.map { " \($0)" } ?? "")"
        case .envSet:
            does = "Set \(request.name ?? "the variable") on Vercel for \((request.targets ?? EnvSet.targets).joined(separator: " and ")), redeploy and check the health route"
        case .redeploy: does = "Redeploy \(request.deployment ?? "the latest production deployment") on Vercel and watch it"
        case .retrigger: does = "Push an empty commit so Vercel builds the head, and watch its deployment"
        case .deploy: does = "Deploy this folder to Vercel \(request.production == true ? "to production" : "as a preview") and watch it"
        case .promote: does = "Promote \(request.deployment ?? "the head commit's deployment") to production (only when the person asked for it)"
        case .rollback: does = "Roll production back to \(request.deployment ?? "an earlier deployment") (only when the person asked for it)"
        case .alias: does = "Point \(request.domain ?? "the domain") at \(request.deployment ?? "the deployment") (only when the person asked for it)"
        case .envRm: does = "Remove \(request.name ?? "the variable") from Vercel (only when the person asked for it)"
        case .setup: does = "Install Vercel's CLI on this Mac with `npm i -g vercel`"
        default: does = "Look with `\(action.rawValue)`"
        }
        return "\(does): \(call)"
    }
}

/// One call under way: who is signed in, the CLI, the folder's git, and what was asked.
struct VercelWork: Sendable {
    let run: VercelRun
    let request: VercelRequest
    let action: VercelAction
    let cli: VercelCLI
    let git: GitFolder
    let who: Who

    var watcher: Watcher { Watcher(cli: cli, clock: run.clock, note: run.note, poll: run.poll) }
    var liveCheck: LiveCheck { LiveCheck(http: run.http) }
    var seconds: Double { request.seconds ?? 600 }

    func outcome() -> VercelOutcome {
        var out = VercelOutcome(action)
        out.facts.user = who.user
        return out
    }

    /// The project as Vercel holds it; a name the team does not have is refused with the names it has.
    func record(_ project: String, team: String?) async throws -> ProjectRecord {
        if let record = try await cli.project(project, scope: team) { return record }
        let names = try await cli.projects(scope: team).map(\.name)
        throw VercelError.call("\(team.map { "Team `\($0)`" } ?? "This account") has no project `\(project)`. Its projects: \(names.isEmpty ? "none" : Router.list(names)). Name one of them in `project`\(action == .link ? ", or `link` with `create: true` to make it" : "").")
    }

    func fact(_ row: DeploymentRow) -> DeploymentFact {
        let meta = row.meta ?? [:]
        func said(_ suffix: String) -> String? { ["github", "gitlab", "bitbucket"].compactMap { meta[$0 + suffix]?.text }.first { !$0.isEmpty } }
        return DeploymentFact(id: row.uid ?? row.id ?? "", url: row.url.map(CLIText.address), state: row.state ?? row.readyState ?? "QUEUED",
                              target: row.target ?? "preview", commit: said("CommitSha"), branch: said("CommitRef"),
                              created: (row.createdAt ?? row.created).map(Self.date), aliases: row.alias.flatMap { $0.isEmpty ? nil : $0.map(CLIText.address) })
    }

    func fact(_ record: InspectRecord) -> DeploymentFact {
        DeploymentFact(id: record.id, url: record.url.map(CLIText.address), state: record.readyState ?? "QUEUED", target: record.target ?? "preview",
                       created: record.createdAt.map(Self.date), reason: record.readyStateReason,
                       aliases: record.aliases.flatMap { $0.isEmpty ? nil : $0.map(CLIText.address) })
    }

    static func date(_ milliseconds: Double) -> String { ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: milliseconds / 1000)) }

    static func functions(_ record: InspectRecord) -> [FunctionFact] {
        var functions: [FunctionFact] = []
        for build in record.builds ?? [] {
            for output in build.output ?? [] where output.type == "lambda" {
                functions.append(FunctionFact(path: output.path ?? "", bytes: Int(output.size ?? 0), regions: output.lambda?.deployedTo))
            }
        }
        return functions.sorted { $0.bytes > $1.bytes }
    }

    /// The address visitors use for a deployment: a production deployment's first alias, else its own address.
    func address(of record: InspectRecord) -> String? {
        if record.target == "production", let alias = record.aliases?.first { return CLIText.address(alias) }
        return record.url.map(CLIText.address)
    }

    /// The commit a call is about: the one it names, else the folder's head. Full, so it matches what Vercel recorded.
    func commit() async throws -> String? {
        if let said = request.commit {
            if said.range(of: #"^[0-9a-f]{40}$"#, options: .regularExpression) != nil { return said }
            guard let full = await git.full(said) else {
                throw VercelError.call("`commit` is `\(said)`, which this folder's git does not know: give a commit of this repository, or leave it out for the head.")
            }
            return full
        }
        return await git.head()
    }

    /// The deployment a commit made, without waiting for one.
    func deployment(of commit: String, project: String, team: String?) async throws -> DeploymentRow? {
        let key = (await git.remote())?.commitKey ?? "githubCommitSha"
        return try await cli.deployments(of: project, scope: team, meta: "\(key)=\(commit)", limit: 5).first
    }

    static func short(_ commit: String) -> String { String(commit.prefix(7)) }
}
