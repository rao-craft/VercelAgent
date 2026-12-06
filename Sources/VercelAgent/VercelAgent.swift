//  WHAT: A site on Vercel, looked after for a request, as a Granite agent package. One tool: an `action` (optional)
//        and its fields. The looks say who is signed in, where a site stands, which deployment a commit made and
//        whether it is live, what a failed build logged, which variables are set (by name), what a team has and uses,
//        and whether a domain or a folder is on Vercel. The acts link a folder, set a variable, redeploy, push an
//        empty commit, deploy a preview, and on the person's own words promote, roll back, point a domain or remove a
//        variable. Every act reads back what it did. It sets its CLI up (`setup`) and signs it in (`login`) itself.
//  IN:   Input: the action and its fields. Beside it, from the host: its folder, the person's ask, the phase of its
//        work the call was made in, the folder it keeps for the agent, and the token it holds for it, if any.
//  OUT:  VercelResult: `granite-answer/1` (paths, notes, made, expected, problems, interactions, action) and the agent's
//        own facts: the team and project and why, the deployment and its state, what the live address and its health
//        route answered, variables by name, a log's last lines, the CLI and its login. Each action is declared to the
//        host (`actions`, `references`): whether it looks or acts, its default phase, the fields it reads and requires,
//        what it makes and the keys it gives, read off the run's own tables; Granite holds every answer to it.
//  PIN:  IT READS THE MOMENT (2026-12-05). A call that names no action does its phase's work: where the site stands
//        while a turn sources, the route while it plans, the head commit's deployment watched to its end while it
//        tests. Where nothing may change (sourcing, strategizing) every call only looks, and an acting one is refused
//        as `call` with the plan step that would do it. Called with no phase, it does as asked.
//  PIN:  A SECRET NEVER RIDES A CALL. The agent runs Vercel's own CLI on the CLI's own login, or on a token the person
//        entered into the host (`VERCEL_TOKEN`, the one secret it declares), which goes into each CLI call's
//        environment and nowhere else: never an argument, a note, an answer or a file. A variable's value is read on
//        this Mac from a file or the environment by its NAME, goes to the CLI's standard input, and is in no call,
//        note, refusal or answer; `env` reads names, never values.
//  PIN:  IT SETS UP AND SIGNS IN ITSELF (2026-12-06). `setup` installs the CLI with npm where the work may change
//        things. `login`, in any phase, starts Vercel's sign-in on its own and answers at once with the page the person
//        opens (`signin`); a later call reads it back. When no sign-in can start, or a token was refused, it asks for a
//        token by name (`secret`), which the host takes. The device and reach refusals name `setup` and `login`.
//  PIN:  THE CLI BY ITS NAME. `vercel` when it is on the PATH the host hands the agent, else `npx --yes
//        vercel@latest`: never a path written here. Always non-interactive, each call under a time limit.
//  PIN:  THE PERSON'S WORDS, NOT THE MODEL'S. `promote`, `rollback`, `alias` and `env-rm` run only when the ask the
//        host hands over says so: a model writes the call, it does not write what the person asked.

import Foundation
import GraniteAgents
import VercelCore

public struct VercelAgent: GraniteAgentPackage {
    public struct Input: Codable, Sendable {
        /// What to do. Left out, the phase of the turn chooses: where the site stands, the route, or the watch.
        public var action: VercelAction?
        /// The Vercel project, by name. Left out, the folder's own.
        public var project: String?
        /// The team, by its slug. Left out, the project's own.
        public var team: String?
        /// A commit of the folder's repository. Left out, the head.
        public var commit: String?
        /// A deployment, by its id or its address.
        public var deployment: String?
        /// A variable's name.
        public var name: String?
        /// Where a variable is set: production, preview, development.
        public var targets: [String]?
        /// Where a variable's value is read from: a file, or an environment variable's name. Never the value.
        public var from: String?
        /// True deploys or redeploys to production.
        public var production: Bool?
        /// The health route asked after a deployment is ready.
        public var path: String?
        /// A domain: to ask about, or to point.
        public var domain: String?
        /// How many: deployments, projects, log lines.
        public var limit: Int?
        /// How long a watch may take.
        public var seconds: Int?
        /// True lets `link` make a project that is not there.
        public var create: Bool?

        public init(action: VercelAction? = nil, project: String? = nil, team: String? = nil, commit: String? = nil, deployment: String? = nil,
                    name: String? = nil, targets: [String]? = nil, from: String? = nil, production: Bool? = nil, path: String? = nil,
                    domain: String? = nil, limit: Int? = nil, seconds: Int? = nil, create: Bool? = nil) {
            self.action = action; self.project = project; self.team = team; self.commit = commit; self.deployment = deployment
            self.name = name; self.targets = targets; self.from = from; self.production = production; self.path = path
            self.domain = domain; self.limit = limit; self.seconds = seconds; self.create = create
        }
    }

    public typealias Event = VercelFrame
    public typealias Output = VercelResult
    public typealias Compute = Void

    public static let word = "vercel"
    public static let summary = "looks after a site on Vercel, in any phase: it says where the site stands and whether the last push is live, watches a commit's deployment until it is ready or failed and then asks the live address and its health route, reads a failed build's log, sets a variable from a file with the type its name needs (never a value in a call), links, redeploys and deploys a preview, and promotes, rolls back, points a domain or removes a variable only when you asked for it. It installs Vercel's CLI and starts its sign-in itself."
    public static let fields = [
        "action": "what to do; left out, the phase chooses (where the site stands, the route for a plan, or the watch). Looks: `whoami`, `status`, `route`, `watch`, `inspect`, `logs`, `env`, `list`, `usage`, `hosting`. Acts: `link`, `env-set`, `redeploy`, `retrigger`, `deploy`. Only on the person's own words: `promote`, `rollback`, `alias`, `env-rm`. This Mac's CLI: `setup` installs it (an act), `login` says who is signed in or starts the sign-in (any phase)",
        "project": "the Vercel project by name; left out, the folder's own (its link, the route kept for it, or the project connected to its repository). With `list`, the project whose deployments are listed",
        "team": "the team's slug, when the project's name is in more than one team or a new project is made; left out, the project's own team",
        "commit": "a commit of the folder's repository, full or short, for `watch`, `inspect`, `logs`, `redeploy` or `list`; left out, the head commit",
        "deployment": "one deployment by its id (`dpl_…`) or its address, for `watch`, `inspect`, `logs`, `redeploy`, `promote`, `rollback` and `alias`; left out, the commit's",
        "name": "the variable's name for `env-set` and `env-rm`, as the code reads it (`NEXT_PUBLIC_API_URL`); never its value",
        "targets": "where `env-set` sets the variable or `env-rm` removes it: any of `production`, `preview`, `development`; left out, `env-set` sets production and preview and `env-rm` removes it everywhere",
        "from": "where `env-set` reads the value: a file in the folder (an env file's `NAME=` line, else the file's whole text) or the name of an environment variable; the value itself is never written in a call",
        "production": "true makes `deploy` or `redeploy` a production deployment, and makes `list` show production only; left out, `deploy` is a preview",
        "path": "the health route asked once a deployment is ready, `/api/health` when left out; its status and first words come back in `live.health`",
        "domain": "a domain: `hosting` says whether it is on Vercel, `alias` points it at `deployment`",
        "limit": "how many to answer, 1 to 100: deployments, projects or log lines",
        "seconds": "how long `watch` waits for a deployment to end, 5 to 3600; 600 when left out",
        "create": "true lets `link` make the project when the team has none by that name; left out, a missing project is refused with the names that are there",
    ]
    public static let guide = """
        Tag vercel for a site on Vercel: whether the last push is live, why a build failed, a variable to set, a \
        folder to link or deploy. It is available in every phase, and a call that names no `action` does what its \
        phase needs: in a question it says where the site stands (its project, the head commit's deployment and its \
        state, what the live address answers); while a plan is written it gives the route (the team and project and \
        why, each variable's name, type and targets, whether a push deploys, what needs the person's word); while \
        the work is checked it watches the head commit's deployment until it is ready or failed, then asks the live \
        address and its health route, and reads a failed build's log. \
        On Vercel going live is a push: after you push, call `{"action": "watch"}` and read `deployment.state`, \
        `live.status` and `live.health` before you say what you pushed is live. A deployment that is ready while its \
        address answers 500 is not live, and `log` then holds the runtime error. \
        Asked whether a push already made is live, `status` (or a call with no `action`) is the answer: it says the \
        head commit's deployment and its state as they are now. A deployment still building is not live yet, and \
        saying so is the answer; `watch` waits for it to end, which can take as long as the build does. Called while \
        the turn gathers its answer, `watch` says where the deployment stands at once and does not wait, unless the \
        person's own message asks to be told once it is live. \
        The looks run in any phase and change nothing: `whoami`; `status`; `route`; `watch` (`commit` or \
        `deployment` for another than the head, `seconds` for longer than ten minutes, `path` for a health route \
        other than /api/health); `inspect` (state, commit, each function's size); `logs` (a failed build's log, or a \
        ready deployment's runtime errors); `env` (names, types and targets); `list` (the projects, and with \
        `project` its deployments); `usage` (deployments and function sizes by project); `hosting` (whether a \
        `domain` or this folder is on Vercel). \
        The acts run while the work is under way or checked, and each reads back what it did: `link` connects the \
        folder to `project`, puts `.env.local` and `.gitignore` back as they were, and makes a new project only with \
        `create: true`; `env-set` sets `name` for `targets` (production and preview when left out) with the type its \
        name needs, then redeploys production and checks the health route; `redeploy` builds a deployment again; \
        `retrigger` pushes an empty commit when a push made no deployment; `deploy` sends the folder as a preview, to \
        production only with `production: true`; a project's first deployment is always production, so it is made only \
        with `production: true`. \
        In a question and while a plan is written it only looks (and signs in, with `login`): an acting call there is \
        refused with the plan step that would do it, so put that step in the plan. \
        A value never rides a call. Give `from`, a file that holds it (`{"action": "env-set", "name": \
        "NEXT_PUBLIC_API_URL", "from": ".env.local"}` reads that file's `NEXT_PUBLIC_API_URL=` line) or the name of \
        an environment variable, and the agent hands it to Vercel unseen; `env` never shows a value either, so never \
        ask the person to paste one and never write one in a field. \
        You do not choose a variable's type: a name that starts with `NEXT_PUBLIC_` (or `VITE_`, `PUBLIC_` and the \
        like) is compiled into the pages, so it is stored as `config`, never as a secret, and everything else is a \
        secret. \
        `promote`, `rollback`, `alias` (a `domain` pointed at a `deployment`) and `env-rm` run only when the person's \
        own request asks for it in so many words; otherwise say what it would do and let them ask. \
        It routes itself: the call's `team` and `project`, else the folder's link, else the route it kept, else the \
        project connected to the folder's repository. When two fit it refuses and lists them: ask the person, never \
        guess. \
        It runs Vercel's own CLI (`vercel`, or `npx --yes vercel@latest`) on the CLI's own login, or on a token the \
        person entered into the host as `VERCEL_TOKEN`, which reaches the CLI unseen: never ask the person to paste a \
        token or a password into the chat. \
        It sets the CLI up and signs it in itself. `setup` installs the CLI with npm while the work is under way \
        (Node.js is the person's: `brew install node`). `login`, in any phase, says who is signed in, or starts \
        Vercel's sign-in (`vercel login`) and answers at once with the page the person opens to approve it, which the \
        host shows them: tell the person to approve it, then call again, and `login` or any call reads it back. When \
        no sign-in can start, or Vercel refused the token, `login` asks the person for a token by its name and the \
        host takes it. \
        A refusal names its fix: `reach` when nobody is signed in (call `login`) or Vercel did not answer in its time, \
        tried again later; `device` when there is no CLI (call `setup`, or the person installs Node.js); `call` is \
        yours to correct, so change the call and never repeat it. \
        An acting answer says what it was asked for in `expected`, what it read back in `made`, and what it could \
        only do in part in `problems`: a problem is not done, so say it, and never call live what `problems` says is \
        not.
        """
    /// Every phase of a host's work. Where nothing may change it only looks: `VercelRun` refuses an acting action there.
    public static let phases: [AgentPhase] = [.sourcing, .strategizing, .craft, .test]
    public static let requires: [AgentRequirement] = [.internet]
    public static let keeps: String? = "its routes: which team and project each folder's calls went to, so a folder routed once is not asked about again; and while a sign-in it started waits for you, that sign-in's page, code and the CLI's output, gone once you are signed in. Names only, never a token, on this Mac only"
    /// The token Vercel's CLI reads from its environment, which the agent may ask the person to enter into the host.
    public static let token = AgentSecret(name: VercelCLI.tokenName,
                                          why: "signs Vercel's CLI in as you for this agent's calls, in place of the browser sign-in; it reaches the CLI's environment and nothing else",
                                          url: VercelCLI.tokenPage)
    /// The one secret it may ask for.
    public static let secrets: [AgentSecret] = [token]
    public static let makes = [
        AgentMake(kind: "link", what: "the folder's link to a Vercel project, which its later calls and the CLI go by",
                  into: [".vercel/*", ".gitignore"], never: "leaves the token line or the `.env*` rule that linking writes, or makes a project the call did not ask for"),
        AgentMake(kind: "deployment", what: "a deployment on Vercel: one built again, the folder sent as a preview, or what production serves",
                  into: [], never: "production from `deploy` unless the call says so; a promotion or a rollback without the person's own words"),
        AgentMake(kind: "env", what: "a variable on a Vercel project, set by name with the type its name needs, or removed",
                  into: [], never: "a value in a call, a note or an answer; a removal without the person's own words"),
        AgentMake(kind: "commit", what: "an empty commit pushed on the folder's branch, so Vercel builds a push that made no deployment",
                  into: [], never: "commits what is staged or edited"),
        AgentMake(kind: "alias", what: "a domain pointed at a deployment", into: [], never: "without the person's own words"),
        AgentMake(kind: "cli", what: "Vercel's CLI on this Mac, installed or updated with npm and read back by its version",
                  into: [], never: "installs Node.js, or anything but Vercel's CLI"),
    ]
    /// What a call may ask it to do, each read off the run's own tables (`VercelActions`): whether it changes anything,
    /// the phase it is the default in, the fields it reads and requires, what it makes and the keys its answer gives.
    public static let actions = VercelActions.all
    /// The table `env-set` chooses a variable's type by: the public prefixes.
    public static let references = [VercelActions.prefixes]
    /// A call is the network's time, not the cores': two at once.
    public static let lanes: Int? = 2

    public static func output(from events: [VercelFrame]) -> VercelResult? { events.compactMap(\.result).last }

    public init() {}

    public func run(_ input: Input, context: Context) -> AsyncThrowingStream<VercelFrame, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let host = context.host
                    let token = HeldSecret(VercelCLI.tokenName, host.secret(VercelCLI.tokenName))
                    let result = try await Self.perform(input, directory: host.directory, ask: host.ask, phase: host.phase, support: host.support,
                                                        run: VercelRun.live(token: token, note: host.note))
                    continuation.yield(.answered(result))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// The whole call: the request with what the host said beside it, the run, the answer fitted to what a host
    /// passes on.
    public static func perform(_ input: Input, directory: String?, ask: String?, phase: AgentPhase? = nil, support: String? = nil,
                               run: VercelRun) async throws -> VercelResult {
        let request = VercelRequest(action: input.action, project: input.project, team: input.team, commit: input.commit, deployment: input.deployment,
                                    name: input.name, targets: input.targets, from: input.from, production: input.production, path: input.path,
                                    domain: input.domain, limit: input.limit, seconds: input.seconds.map(Double.init), create: input.create,
                                    directory: directory, ask: ask, moment: phase.flatMap { VercelMoment(rawValue: $0.rawValue) }, support: support)
        return VercelResult(try await run.run(request)).fitted()
    }
}
