import Foundation

// The looks: each reads Vercel and the folder and changes nothing, so each runs in every phase.

extension VercelWork {
    func keep(_ route: Route) {
        guard let team = route.team, let project = route.project else { return }
        Routes.keep(folder: request.directory, team: team, project: project, in: request.support, at: run.clock.now())
    }

    /// The team and the project the call goes to, said in the answer. A look keeps a route it found the long way (the
    /// folder's link, its repository); an act keeps its route once it has done its work.
    func routed(needsProject: Bool, mayCreate: Bool = false, into out: inout VercelOutcome) async throws -> Route {
        let router = Router(cli: cli, git: git, who: who, directory: request.directory, support: request.support)
        let route = try await router.resolve(team: request.team, project: request.project, needsProject: needsProject, mayCreate: mayCreate)
        out.facts.team = route.team
        out.facts.project = route.project
        if !route.why.isEmpty { out.facts.route = route.why }
        if !action.acts, request.project == nil { keep(route) }
        return route
    }

    func whoami() -> VercelOutcome {
        var out = outcome()
        out.facts.team = who.team
        out.facts.teams = who.teams.map(\.slug)
        out.notes.append("Signed in to Vercel as \(who.user)\(who.teams.isEmpty ? "" : ", in \(Router.list(who.teams.map(\.slug)))"), \(run.token == nil ? "with the CLI's own login" : "with the token the host holds (`\(VercelCLI.tokenName)`)").")
        return out
    }

    /// Where the site stands: its link, its latest deployments, the head commit's deployment, what the live address
    /// answers.
    func status() async throws -> VercelOutcome {
        var out = outcome()
        let route = try await routed(needsProject: false, into: &out)
        if request.directory != nil { out.facts.linked = FolderLink.read(request.directory) != nil }
        guard let project = route.project else {
            out.facts.teams = who.teams.map(\.slug)
            out.notes.append("No Vercel project is known for this folder: it has no link, no route is kept for it, and no project in \(Router.list(who.teams.map(\.slug))) is connected to its repository. `list` shows the projects; `link` connects the folder to one.")
            return out
        }
        let record = try await record(project, team: route.team)
        out.facts.repository = record.link.flatMap { link in link.org.flatMap { org in link.repo.map { org + "/" + $0 } } }
        out.facts.productionBranch = record.link?.productionBranch
        let rows = try await cli.deployments(of: project, scope: route.team, limit: request.limit ?? 5)
        out.facts.deployments = rows.map(fact)
        out.notes.append("\(route.team.map { $0 + "/" } ?? "")\(project)\(route.why.isEmpty ? "" : " (\(route.why))") has \(rows.isEmpty ? "no deployments yet" : "its latest \(rows.count) deployment\(rows.count == 1 ? "" : "s") in `deployments`, newest first").")
        if let head = await git.head() {
            out.facts.commit = head
            out.facts.branch = await git.branch()
            let pushed = await git.isPushed(head)
            out.facts.pushed = pushed
            var mine = rows.first { fact($0).commit == head }
            if mine == nil { mine = try await deployment(of: head, project: project, team: route.team) }
            if let mine {
                let made = fact(mine)
                out.facts.deployment = made
                out.notes.append("The head commit \(Self.short(head)) has the deployment \(made.id) (\(made.target ?? "preview")): \(made.state).")
            } else {
                out.notes.append("The head commit \(Self.short(head)) has no deployment\(pushed == false ? ": it is on no remote branch, so nothing has been pushed for Vercel to build" : "").")
            }
        }
        let address = record.targets?.production?.alias?.first ?? rows.first { ($0.target ?? "") == "production" && ($0.state ?? $0.readyState) == "READY" }?.url
        if let address {
            let live = await liveCheck.check(address, path: request.path, health: request.path != nil)
            out.facts.live = live
            out.notes.append("Live at \(live.address): \(live.status.map { "answers \($0)" } ?? "did not answer (\(live.error ?? "no answer"))").")
        } else {
            out.notes.append("Nothing of \(project) is live yet: it has no ready production deployment.")
        }
        return out
    }

    /// The route a plan needs: which team and project and why, the variables by name, whether a push deploys, and
    /// what would need the person's word.
    func route() async throws -> VercelOutcome {
        var out = outcome()
        let route = try await routed(needsProject: false, into: &out)
        out.facts.teams = who.teams.map(\.slug)
        out.facts.needsWord = VercelAction.allCases.filter(\.needsWords).map(\.rawValue)
        let words = "`promote`, `rollback`, `alias` and `env-rm` run only when the person's own request asks for them."
        guard let project = route.project else {
            out.notes.append("No Vercel project is known for this folder (teams: \(Router.list(who.teams.map(\.slug)))). A plan links it first: `link` with `project` (and `create: true` when the project is new), then a push or `deploy`.")
            out.notes.append(words)
            return out
        }
        let record = try await record(project, team: route.team)
        let repository = record.link.flatMap { link in link.org.flatMap { org in link.repo.map { org + "/" + $0 } } }
        out.facts.repository = repository
        out.facts.productionBranch = record.link?.productionBranch
        out.facts.pushDeploys = repository != nil
        out.facts.branch = await git.branch()
        out.notes.append("Calls go to \(route.team.map { $0 + "/" } ?? "")\(project)\(route.why.isEmpty ? "" : ": \(route.why)").")
        if let repository {
            let main = record.link?.productionBranch ?? "the production branch"
            out.notes.append("A push to `\(main)` of \(repository) deploys to production, and a push to any other branch makes a preview: going live is a push, then `watch`.")
            if let branch = out.facts.branch, let production = record.link?.productionBranch, branch != production {
                out.notes.append("This folder is on `\(branch)`: a push from here makes a preview, not production.")
            }
        } else {
            out.notes.append("No repository is connected to \(project), so a push deploys nothing: `deploy` sends the folder as a preview, and to production with `production: true`.")
        }
        let envs = try await cli.envs(of: project, scope: route.team)
        out.facts.envs = envs.map(Self.fact)
        out.notes.append("\(envs.count) variable\(envs.count == 1 ? " is" : "s are") set, by name, type and targets in `envs`; a value is never read. `env-set` picks the type a name needs (a public prefix such as NEXT_PUBLIC_ is `config`, anything else a `secret`) and redeploys.")
        out.notes.append(words)
        return out
    }

    static func fact(_ row: EnvRow) -> EnvFact {
        EnvFact(name: row.key, type: EnvRule.type(of: row).rawValue, targets: row.target?.values ?? [], branch: row.gitBranch)
    }

    /// A deployment watched to its end; then, ready, asked from outside, and failed, its log read.
    @discardableResult
    func watched(_ deployment: String, team: String?, from row: DeploymentFact? = nil, into out: inout VercelOutcome) async throws -> InspectRecord {
        let (record, waited, timedOut) = try await watcher.settle(deployment, scope: team, seconds: answersAtOnce ? 0 : seconds)
        var said = fact(record)
        said.commit = row?.commit
        said.branch = row?.branch
        out.facts.deployment = said
        out.facts.waited = Int(waited.rounded())
        let state = said.state
        if timedOut, answersAtOnce {
            out.notes.append("\(record.id) is \(state.lowercased()), so it is not live yet. Asked while the turn gathers its answer, a watch says where the deployment stands and does not wait: waiting for it to finish is a build's work, or the person's to ask for (\"tell me once it is live\").")
            return record
        }
        if timedOut {
            out.problems.append(VercelProblem("timeout", "\(record.id) is still \(state.lowercased()) after \(Int(seconds)) seconds: call `watch` again with `deployment`, or give more `seconds`."))
            return record
        }
        switch state {
        case "READY":
            guard let address = address(of: record) else { break }
            let live = await liveCheck.check(address, path: request.path)
            out.facts.live = live
            out.problems += LiveCheck.problems(live, askedPath: request.path != nil)
            out.notes.append("\(record.id) (\(said.target ?? "preview")) is ready after \(Int(waited.rounded())) seconds. \(live.address) \(live.status.map { "answers \($0)" } ?? "did not answer")\(live.health.map { h in "; \(h.path) \(h.status.map { "answers \($0)" } ?? "did not answer")" } ?? "").")
            if [live.status, live.health?.status].contains(where: { ($0 ?? 0) >= 500 }) {
                do {
                    let errors = try await cli.runtimeErrors(record.id, scope: team, limit: 5)
                    if !errors.isEmpty { out.facts.log = errors.map(Self.line) }
                } catch let error as VercelError {
                    out.problems.append(VercelProblem("logs", "The runtime errors could not be read: \(error.description)"))
                }
            }
        case "ERROR":
            let lines = try await cli.buildLog(record.id, scope: team).compactMap(\.text).filter { !$0.isEmpty }
            out.facts.log = Array(lines.suffix(request.limit ?? 30))
            out.problems.append(VercelProblem("failed", "The build of \(record.id) failed\(record.readyStateReason.map { ": \($0)" } ?? ""). The end of its log is in `log`: fix what it names and push again, or `redeploy` when the failure was not the code's (a fetch that timed out)."))
        default:
            out.problems.append(VercelProblem(state == "CANCELED" ? "canceled" : "failed", "\(record.id) ended \(state.lowercased()): `redeploy` builds it again."))
        }
        return record
    }

    static func line(_ record: RuntimeLine.Record) -> String {
        let status = record.statusCode?.text ?? record.httpStatus?.text
        let request = [record.requestMethod, record.requestPath, status].compactMap { $0 }.joined(separator: " ")
        return [record.level, request.isEmpty ? nil : request, record.message].compactMap { $0 }.joined(separator: " | ")
    }

    /// Whether a watch says where the deployment stands at once, without waiting: called while the turn gathers what its
    /// answer stands on, unless the person's own message asks to be told once it is live (`Words.asksToWait`).
    ///
    /// PIN: A QUESTION'S WATCH DOES NOT WAIT (2026-12-06, parity G77). Asked "Is the last push live yet?" while the
    /// deployment was building, a turn called `status`, which said so, then `watch` three times at 300 seconds each,
    /// and was cut at 905 s with no answer. In a question a deployment still building is the answer, and waiting for it
    /// is a build's work. The call's `seconds` say how long to wait where waiting is the work; whether it is, in a
    /// question, is the person's to say, as the moment reads it, not a field the model filled.
    var answersAtOnce: Bool { request.moment == .sourcing && !Words.asksToWait(request.ask) }

    /// The commit's deployment watched until it is ready or failed: the check that a push went live.
    func watch() async throws -> VercelOutcome {
        var out = outcome()
        if let deployment = request.deployment {
            let route = try await routed(needsProject: false, into: &out)
            try await watched(deployment, team: route.team, into: &out)
            return out
        }
        let route = try await routed(needsProject: true, into: &out)
        guard let project = route.project else { return out }
        guard let commit = try await commit() else {
            throw VercelError.call("`watch` watches a commit's deployment, and this folder has no git head: give `commit` or `deployment`.")
        }
        out.facts.commit = commit
        let key = (await git.remote())?.commitKey ?? "githubCommitSha"
        var row = try await cli.deployments(of: project, scope: route.team, meta: "\(key)=\(commit)", limit: 5).first
        if row == nil {
            let pushed = await git.isPushed(commit)
            out.facts.pushed = pushed
            if pushed == false {
                out.problems.append(VercelProblem("not-pushed", "Commit \(Self.short(commit)) is on no remote branch, so no push has asked Vercel for a deployment: push it, then `watch` again."))
                return out
            }
            if answersAtOnce {
                out.notes.append("No deployment of \(Self.short(commit)) is there yet: a push takes a moment to become one, so it is not live. Asked while the turn gathers its answer, a watch does not wait for it: that is a build's work, or the person's to ask for.")
                return out
            }
            let window = min(seconds, 90)
            try await run.clock.sleep(run.poll)
            row = try await watcher.deployment(of: commit, key: key, project: project, scope: route.team, window: window - run.poll)
            if row == nil {
                out.problems.append(VercelProblem("no-deployment", "No deployment came for \(Self.short(commit)) in \(Int(window)) seconds: the push made none. `retrigger` pushes an empty commit that makes one; `route` says whether \(project) is connected to this repository."))
                return out
            }
        }
        guard let row else { return out }
        let said = fact(row)
        try await watched(said.id, team: route.team, from: said, into: &out)
        return out
    }

    /// The deployment a call is about: the one it names, else its commit's, else the head's, else the newest.
    func subject(into out: inout VercelOutcome) async throws -> (id: String, team: String?, row: DeploymentFact?) {
        if let deployment = request.deployment {
            let route = try await routed(needsProject: false, into: &out)
            return (deployment, route.team, nil)
        }
        let route = try await routed(needsProject: true, into: &out)
        guard let project = route.project else { throw VercelError.call("Name the deployment in `deployment`.") }
        if let commit = try await commit(), let row = try await deployment(of: commit, project: project, team: route.team) {
            let said = fact(row)
            return (said.id, route.team, said)
        }
        if let said = request.commit {
            throw VercelError.call("No deployment of \(project) was built from `\(said)`: `list` with `project` shows its deployments and their commits.")
        }
        guard let newest = try await cli.deployments(of: project, scope: route.team, limit: 1).first else {
            throw VercelError.call("\(project) has no deployments yet: push to its repository or `deploy` the folder first.")
        }
        let said = fact(newest)
        return (said.id, route.team, said)
    }

    /// One deployment: its state, its commit, its functions with their sizes.
    func inspect() async throws -> VercelOutcome {
        var out = outcome()
        let subject = try await subject(into: &out)
        let record = try await cli.inspect(subject.id, scope: subject.team)
        var said = fact(record)
        let row: DeploymentFact
        if let known = subject.row { row = known } else { row = fact(try await cli.record(of: record.id, scope: subject.team)) }
        said.commit = row.commit
        said.branch = row.branch
        out.facts.deployment = said
        out.facts.project = out.facts.project ?? record.name
        let functions = Self.functions(record)
        out.facts.functions = functions
        out.notes.append("\(said.id) (\(said.target ?? "preview")) is \(said.state)\(said.commit.map { ", built from \(Self.short($0))\(said.branch.map { " on `\($0)`" } ?? "")" } ?? "")\(said.reason.map { ": \($0)" } ?? "").")
        if let largest = functions.first {
            out.notes.append("\(functions.count) function\(functions.count == 1 ? "" : "s"), \(Self.size(functions.reduce(0) { $0 + $1.bytes })) in all; the largest is \(largest.path) (\(Self.size(largest.bytes))).")
        }
        return out
    }

    static func size(_ bytes: Int) -> String {
        bytes >= 1_048_576 ? String(format: "%.1f MB", Double(bytes) / 1_048_576) : bytes >= 1024 ? String(format: "%.0f KB", Double(bytes) / 1024) : "\(bytes) bytes"
    }

    /// A failed build's log, or a running deployment's runtime errors.
    func logs() async throws -> VercelOutcome {
        var out = outcome()
        let subject = try await subject(into: &out)
        let record = try await cli.inspect(subject.id, scope: subject.team)
        var said = fact(record)
        said.commit = subject.row?.commit
        said.branch = subject.row?.branch
        out.facts.deployment = said
        if said.state == "READY" {
            let errors = try await cli.runtimeErrors(record.id, scope: subject.team, limit: request.limit ?? 20)
            out.facts.log = errors.map(Self.line)
            out.notes.append(errors.isEmpty ? "\(record.id) is ready and has logged no runtime error in the last half hour."
                : "\(record.id) is ready; `log` holds its latest \(errors.count) runtime error\(errors.count == 1 ? "" : "s"), newest first.")
        } else {
            let lines = try await cli.buildLog(record.id, scope: subject.team).compactMap(\.text).filter { !$0.isEmpty }
            out.facts.log = Array(lines.suffix(request.limit ?? 40))
            out.notes.append("\(record.id) is \(said.state)\(said.reason.map { " (\($0))" } ?? ""); `log` holds the end of its build log.")
        }
        return out
    }

    /// The project's variables by name, type and targets. Never a value.
    func env() async throws -> VercelOutcome {
        var out = outcome()
        let route = try await routed(needsProject: true, into: &out)
        guard let project = route.project else { return out }
        let envs = try await cli.envs(of: project, scope: route.team)
        out.facts.envs = envs.map(Self.fact)
        out.notes.append("\(envs.count) variable\(envs.count == 1 ? "" : "s") on \(route.team.map { $0 + "/" } ?? "")\(project), by name, type and targets. A value is never read, shown or passed on: `env-set` reads one from a file or the environment by its name.")
        return out
    }

    /// The teams to read when a call is about more than one project: the one it names, else all of them.
    func teams() throws -> [String] {
        guard let asked = request.team else { return who.teams.map(\.slug) }
        guard let slug = who.slug(asked) else {
            throw VercelError.call("\(who.user) is not in a team `\(asked)`: the teams are \(Router.list(who.teams.map(\.slug))). Say one of them in `team`.")
        }
        return [slug]
    }

    static func fact(_ project: ProjectRecord, team: String?) -> ProjectFact {
        ProjectFact(name: project.name, team: team, repository: project.link.flatMap { link in link.org.flatMap { org in link.repo.map { org + "/" + $0 } } },
                    productionBranch: project.link?.productionBranch, framework: project.framework,
                    live: project.targets?.production?.alias?.first.map(CLIText.address))
    }

    /// With `project`, its deployments; without, the projects of the team (of every team when none is named).
    func list() async throws -> VercelOutcome {
        var out = outcome()
        if request.project != nil {
            let route = try await routed(needsProject: true, into: &out)
            guard let project = route.project else { return out }
            var meta: String?
            if request.commit != nil, let commit = try await commit() { meta = "\((await git.remote())?.commitKey ?? "githubCommitSha")=\(commit)" }
            let rows = try await cli.deployments(of: project, scope: route.team, meta: meta, production: request.production == true, limit: request.limit ?? 10)
            out.facts.deployments = rows.map(fact)
            out.notes.append("\(rows.count) deployment\(rows.count == 1 ? "" : "s") of \(project)\(request.production == true ? " in production" : ""), newest first.")
            return out
        }
        var projects: [ProjectFact] = []
        let teams = try teams()
        for team in teams {
            projects += try await cli.projects(scope: team, limit: request.limit ?? 20).map { Self.fact($0, team: team) }
        }
        out.facts.teams = teams
        out.facts.projects = projects
        out.notes.append("\(projects.count) project\(projects.count == 1 ? "" : "s") in \(Router.list(teams)). `list` with `project` shows one project's deployments.")
        return out
    }

    /// Deployments and function sizes by project.
    func usage() async throws -> VercelOutcome {
        var out = outcome()
        var subjects: [(team: String?, project: String)] = []
        if request.project != nil {
            let route = try await routed(needsProject: true, into: &out)
            if let project = route.project { subjects = [(route.team, project)] }
        } else {
            let teams = try teams()
            out.facts.teams = teams
            for team in teams { subjects += try await cli.projects(scope: team, limit: request.limit ?? 10).map { (team, $0.name) } }
        }
        let window = 20
        var usage: [UsageFact] = []
        for subject in subjects {
            run.note("vercel: reading \(subject.project)")
            let rows = try await cli.deployments(of: subject.project, scope: subject.team, limit: window)
            func state(_ row: DeploymentRow) -> String { row.state ?? row.readyState ?? "" }
            var fact = UsageFact(project: subject.team.map { $0 + "/" + subject.project } ?? subject.project, deployments: rows.count,
                                 ready: rows.filter { state($0) == "READY" }.count, failed: rows.filter { state($0) == "ERROR" }.count,
                                 production: rows.filter { $0.target == "production" }.count, functions: 0, functionBytes: 0)
            if let serving = rows.first(where: { $0.target == "production" && state($0) == "READY" }) ?? rows.first(where: { state($0) == "READY" }),
               let id = serving.uid ?? serving.id {
                let functions = Self.functions(try await cli.inspect(id, scope: subject.team))
                fact.functions = functions.count
                fact.functionBytes = functions.reduce(0) { $0 + $1.bytes }
                fact.largest = functions.first
            }
            usage.append(fact)
        }
        out.facts.usage = usage
        out.notes.append("Each project's counts are over its latest \(window) deployments; its functions are those of the newest ready production deployment. Vercel's bill is not read: the CLI has no command for it.")
        return out
    }

    /// Whether a domain, or this folder, is on Vercel.
    func hosting() async throws -> VercelOutcome {
        var out = outcome()
        if let asked = request.domain {
            var host = asked
            if let scheme = host.range(of: "://") { host = String(host[scheme.upperBound...]) }
            host = String(host.split(separator: "/").first ?? Substring(host)).lowercased()
            guard !host.isEmpty, let url = URL(string: "https://" + host) else { throw VercelError.call("`domain` is `\(asked)`, which is not an address: give a domain such as `example.com`.") }
            var holder: (team: String, project: String?)?
            for team in try teams() {
                if let domain = try await cli.domain(host, scope: team) {
                    holder = (team, domain.projects?.compactMap(\.name).first)
                } else if let deployment = try await cli.found(host, scope: team) {
                    holder = (team, deployment.name)
                }
                if holder != nil { break }
            }
            let outside = await run.http.get(url, seconds: 20)
            let served = outside.server?.lowercased().contains("vercel") ?? false
            var why: String
            if let holder {
                why = "\(host) is a domain of team `\(holder.team)`\(holder.project.map { ", serving the project `\($0)`" } ?? ", attached to no project")"
            } else {
                why = "\(host) is in none of \(who.user)'s teams (\(Router.list(try teams())))"
            }
            if let server = outside.server { why += "; asked from outside, its server says `\(server)`" }
            else if let status = outside.status { why += "; asked from outside it answers \(status) and names no server" }
            else { why += "; asked from outside it did not answer (\(outside.error ?? "no answer"))" }
            out.facts.hosting = HostingFact(subject: host, onVercel: holder != nil || served, team: holder?.team, project: holder?.project, server: outside.server, why: why + ".")
            out.notes.append(why + ".")
            return out
        }
        let route = try await routed(needsProject: false, into: &out)
        let subject = request.directory.map { ($0 as NSString).lastPathComponent } ?? "this call's folder"
        let why = route.project.map { "\(subject) goes to \(route.team.map { $0 + "/" } ?? "")\($0): \(route.why)" }
            ?? "\(subject) has no link, no kept route, and no project in \(Router.list(who.teams.map(\.slug))) is connected to its repository"
        out.facts.hosting = HostingFact(subject: subject, onVercel: route.project != nil, team: route.team, project: route.project, server: nil, why: why + ".")
        out.notes.append(why + ".")
        return out
    }
}
