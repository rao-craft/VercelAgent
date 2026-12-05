import Foundation

// The acts: each changes something on Vercel or in the folder, then reads back what it did. What the read-back shows
// goes in `made`; what it does not show is a problem, never a guess.

/// `env-set`'s defaults.
enum EnvSet {
    /// Where a variable is set when the call does not say: where visitors and reviewers are.
    static let targets = ["production", "preview"]
}

extension VercelWork {
    /// Links the folder to a project, and puts back what linking changes beside the link.
    func link() async throws -> VercelOutcome {
        var out = outcome()
        guard let directory = request.directory else { return out }
        let create = request.create == true
        let route = try await routed(needsProject: true, mayCreate: create, into: &out)
        guard let project = route.project, let team = route.team else {
            throw VercelError.call("`link` needs the team the project is in: say it in `team` (\(Router.list(who.teams.map(\.slug)))).")
        }
        if try await cli.project(project, scope: team) == nil {
            // PIN: `vercel link --yes --project P` MAKES P when the team has none. A project is never made by a
            // misspelt name: it is made only when the call says `create: true`.
            guard create else {
                let names = try await cli.projects(scope: team).map(\.name)
                throw VercelError.call("Team `\(team)` has no project `\(project)`, and linking would make it. Its projects: \(names.isEmpty ? "none" : Router.list(names)). Name one of them, or say `create: true` to make `\(project)`.")
            }
        }
        out.expected = [VercelExpected(.link, "\(team)/\(project)")]
        let was = FolderLink.read(directory)
        let putBack = LinkPutBack(directory: directory)
        let answer: LinkRecord
        do {
            answer = try await cli.link(project: project, scope: team)
        } catch {
            // A link that failed half way may still have written beside itself: that is put back before the refusal.
            _ = try putBack.restore()
            throw error
        }
        out.notes += try putBack.restore()
        out.paths = putBack.changed()
        out.facts.did = "linked"
        out.facts.linked = FolderLink.read(directory) != nil
        let teamID = who.teams.first { $0.slug == team }?.id
        if let now = FolderLink.read(directory), now.projectName == project || now.projectId == answer.link?.projectId, teamID == nil || now.orgId == teamID {
            let state: VercelMade.State = was == nil ? .written : was == now ? .unchanged : .rewritten
            out.made = [VercelMade(.link, "\(team)/\(project)", path: ".vercel/project.json", state: state)]
            out.notes.append("This folder is linked to \(team)/\(project)\(state == .unchanged ? " (it already was)" : ""): .vercel/project.json says so.")
        } else {
            out.problems.append(VercelProblem("read-back", "The CLI said it linked the folder, and .vercel/project.json does not name \(team)/\(project): read the file, then `link` again."))
        }
        if answer.projectCreated == true {
            out.notes.append("The project `\(project)` was made in `\(team)`: it had none by that name. Vercel sends a new project's first deployment to production.")
        }
        if out.paths.contains(".gitignore") {
            out.notes.append("`.vercel` is now in .gitignore: the link is this Mac's and is not committed.")
        }
        keep(route)
        return out
    }

    /// Sets a variable: the type its name needs, the value from a file or the environment, then a redeploy and the
    /// health route.
    func envSet() async throws -> VercelOutcome {
        guard let name = request.name, let from = request.from else { return outcome() }
        let value = try ValueSource.read(from, name: name, directory: request.directory, environment: run.environment)
        let redactor = Redactor([value])
        do {
            return redactor.clean(try await envSet(name, value: value))
        } catch let error as VercelError {
            throw redactor.clean(error)
        }
    }

    private func envSet(_ name: String, value: String) async throws -> VercelOutcome {
        var out = outcome()
        let route = try await routed(needsProject: true, into: &out)
        guard let project = route.project else { return out }
        let targets = EnvRule.targets.filter((request.targets ?? EnvSet.targets).contains)
        let plan = EnvRule.plan(name: name, targets: targets)
        out.expected = [VercelExpected(.env, name)]
        let before = try await cli.envs(of: project, scope: route.team).filter { $0.key == name }
        for group in plan {
            run.note("vercel: setting \(name) for \(group.targets.joined(separator: ", ")) as \(group.type.rawValue)")
            _ = try await cli.envAdd(name, targets: group.targets, type: group.type.rawValue, project: project, scope: route.team, value: value)
        }
        let after = try await cli.envs(of: project, scope: route.team).filter { $0.key == name }
        out.facts.envs = after.map(Self.fact)
        out.facts.did = before.isEmpty ? "added" : "replaced"
        var missing: [String] = []
        for group in plan {
            for target in group.targets where !after.contains(where: { ($0.target?.values ?? []).contains(target) && EnvRule.type(of: $0) == group.type }) {
                missing.append("\(target) as \(group.type.rawValue)")
            }
        }
        if missing.isEmpty {
            out.made.append(VercelMade(.env, name))
        } else {
            out.problems.append(VercelProblem("read-back", "\(name) was sent, and Vercel does not list it for \(missing.joined(separator: ", ")): `env` shows what is there."))
        }
        let typed = plan.map { "\($0.type.rawValue) for \($0.targets.joined(separator: " and "))" }.joined(separator: ", ")
        var why = ""
        if let prefix = EnvRule.publicPrefix(of: name) {
            why = " A `\(prefix)` name is compiled into the pages a visitor loads, so Vercel refuses it as a secret."
        } else if plan.contains(where: { $0.type == .config }) {
            why = " Vercel keeps no secret in development, so there it is `config`."
        }
        out.notes.append("\(name) is \(before.isEmpty ? "set" : "set again") on \(route.team.map { $0 + "/" } ?? "")\(project): \(typed).\(why) Its value was read on this Mac and passed to the CLI's standard input: it is in no call, note or answer.")
        keep(route)
        guard targets.contains("production") else {
            out.notes.append("Nothing was redeployed: a preview or development variable reaches the next build of its own target.")
            return out
        }
        // A variable reaches a deployment when it is built, so the change is not live until production is rebuilt.
        guard let serving = try await cli.deployments(of: project, scope: route.team, production: true, limit: 1).first, let id = serving.uid ?? serving.id else {
            out.notes.append("\(project) has no production deployment yet, so there was nothing to redeploy: its first build will have \(name).")
            return out
        }
        out.expected.append(VercelExpected(.deployment, "production"))
        let changed = try await cli.redeploy(id, production: true, scope: route.team)
        guard let fresh = changed.deployment?.id else {
            out.problems.append(VercelProblem("read-back", "`vercel redeploy \(id)` answered no deployment: `status` shows what is there."))
            return out
        }
        let record = try await watched(fresh, team: route.team, from: fact(serving), into: &out)
        if record.readyState == "READY", !out.problems.contains(where: { $0.kind == "timeout" }) {
            out.made.append(VercelMade(.deployment, "production"))
            if var health = out.facts.live?.health, health.status == 200 {
                let named = health.says?.contains(name) ?? false
                health.named = named
                out.facts.live?.health = health
                out.notes.append(named ? "\(health.path) of the new deployment names \(name): the build has it."
                    : "\(health.path) of the new deployment does not name \(name), so it cannot say whether the build has it: read the page that uses it.")
            }
        }
        return out
    }

    /// Builds a deployment again: the one named, else the commit's, else what production serves.
    func redeploy() async throws -> VercelOutcome {
        var out = outcome()
        let route = try await routed(needsProject: request.deployment == nil, into: &out)
        var source: String
        var row: DeploymentFact?
        if let named = request.deployment {
            source = named
        } else if let project = route.project {
            if request.commit != nil, let commit = try await commit() {
                guard let found = try await deployment(of: commit, project: project, team: route.team) else {
                    throw VercelError.call("No deployment of \(project) was built from \(Self.short(commit)), so there is nothing to build again: push it, or `retrigger` when it is pushed and made none.")
                }
                row = fact(found)
            } else {
                guard let serving = try await cli.deployments(of: project, scope: route.team, production: true, limit: 1).first else {
                    throw VercelError.call("\(project) has no production deployment to build again: push to its repository or `deploy` the folder first.")
                }
                row = fact(serving)
            }
            source = row?.id ?? ""
        } else {
            return out
        }
        let before = try await cli.inspect(source, scope: route.team)
        source = before.id
        let production = request.production == true || before.target == "production"
        let target = production ? "production" : "preview"
        out.expected = [VercelExpected(.deployment, target)]
        let changed = try await cli.redeploy(source, production: request.production == true, scope: route.team)
        guard let fresh = changed.deployment?.id else {
            out.problems.append(VercelProblem("read-back", "`vercel redeploy \(source)` answered no deployment: `status` shows what is there."))
            return out
        }
        out.facts.did = "redeployed"
        let record = try await watched(fresh, team: route.team, from: row, into: &out)
        if record.readyState == "READY", !out.problems.contains(where: { $0.kind == "timeout" }) { out.made = [VercelMade(.deployment, target)] }
        out.notes.insert("\(source) was built again as \(fresh) (\(target)).", at: 0)
        if request.deployment == nil { keep(route) }
        return out
    }

    /// For a push that made no deployment: an empty commit on the branch, pushed, and its deployment watched.
    func retrigger() async throws -> VercelOutcome {
        var out = outcome()
        let route = try await routed(needsProject: true, into: &out)
        guard let project = route.project else { return out }
        guard let head = await git.head(), let branch = await git.branch() else {
            throw VercelError.call("`retrigger` commits on the branch the folder is on, and this folder is on none (no git, or a detached head): check a branch out first.")
        }
        guard let remote = await git.remote() else {
            throw VercelError.call("`retrigger` pushes, and this folder's branch has no remote: add one and push first.")
        }
        if let made = try await deployment(of: head, project: project, team: route.team) {
            let said = fact(made)
            throw VercelError.call("The head commit \(Self.short(head)) already has a deployment (\(said.id), \(said.state)): `redeploy` builds it again, `watch` follows it. `retrigger` is for a push that made none.")
        }
        if await git.isPushed(head) == false {
            throw VercelError.call("The head commit \(Self.short(head)) is on no remote branch: a plain push is what makes its deployment. Push it, then `watch`.")
        }
        out.expected = [VercelExpected(.commit, branch), VercelExpected(.deployment, branch == out.facts.productionBranch ? "production" : "deployment")]
        let name = await git.remoteName()
        guard let commit = await git.emptyCommit("Trigger a deployment", branch: branch, head: head) else {
            throw VercelError.call("git could not make an empty commit on `\(branch)` (the branch moved, or the folder is mid-rebase): nothing was changed. Finish what the folder is in the middle of, then call again.")
        }
        let pushed = await git.push(name, branch: branch)
        guard let pushed, pushed.status == 0, await git.remoteHead(name, branch: branch) == commit else {
            // The push did not land, so the empty commit is taken back: the branch is where it was.
            _ = await git.git(["update-ref", "-m", "vercel: retrigger taken back", "refs/heads/" + branch, head, commit])
            let said = (pushed?.stderr ?? "").components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.last { !$0.isEmpty } ?? "git did not answer"
            throw VercelError.reach("The empty commit could not be pushed to \(remote.path) (\(said)), so it was taken back and `\(branch)` is where it was. If the Mac is locked, unlock it; then call again.")
        }
        out.facts.did = "retriggered"
        out.facts.commit = commit
        out.facts.branch = branch
        out.facts.pushed = true
        out.made = [VercelMade(.commit, branch)]
        out.notes.append("An empty commit \(Self.short(commit)) (\"Trigger a deployment\") was made on `\(branch)` and pushed to \(remote.path); what is staged and edited in the folder is as it was.")
        try await run.clock.sleep(run.poll)
        guard let row = try await watcher.deployment(of: commit, key: remote.commitKey, project: project, scope: route.team, window: min(seconds, 90)) else {
            out.problems.append(VercelProblem("no-deployment", "The empty commit made no deployment either: \(project) is not building pushes to \(remote.path). `route` says which repository it is connected to; reconnect it in the project's Git settings on vercel.com, or `deploy` the folder."))
            return out
        }
        let said = fact(row)
        let record = try await watched(said.id, team: route.team, from: said, into: &out)
        out.expected[1].name = said.target ?? "preview"
        if record.readyState == "READY", !out.problems.contains(where: { $0.kind == "timeout" }) { out.made.append(VercelMade(.deployment, said.target ?? "preview")) }
        keep(route)
        return out
    }

    /// Sends the folder as it is: a preview, and production only when the call says so.
    func deploy() async throws -> VercelOutcome {
        var out = outcome()
        guard let directory = request.directory else { return out }
        // PIN: A LINKED FOLDER ONLY. `vercel deploy --yes` in a folder with no link makes a project named after the
        // folder and sends its first deployment to production. So the link comes first, by its own call.
        guard let link = FolderLink.read(directory) else {
            throw VercelError.call("This folder is linked to no Vercel project, and deploying it would make one named after the folder and put it in production. `link` it first (with `project`, and `create: true` when the project is new), then `deploy`.")
        }
        let route = try await routed(needsProject: true, into: &out)
        if let project = route.project, project != link.projectName, project != link.projectId {
            throw VercelError.call("The folder is linked to `\(link.projectName ?? link.projectId)` and the call names `\(project)`: `deploy` sends the folder to the project it is linked to. `link` it to `\(project)` first, or leave `project` out.")
        }
        let wanted = request.production == true ? "production" : "preview"
        // PIN: A PROJECT'S FIRST DEPLOYMENT IS PRODUCTION, whatever the CLI is told: its address is public at once.
        // Outward needs the call to say so, so a preview of a project that has no deployment yet is refused before
        // the CLI runs, and the first deployment is made only by a call that says `production: true`.
        if request.production != true, let project = route.project ?? link.projectName,
           try await record(project, team: route.team).targets?.production?.id == nil {
            throw VercelError.call("`\(project)` has no production deployment yet, and Vercel sends a project's first deployment to production whatever is asked: its address is public at once. Nothing was sent. Say `production: true` to make that first deployment, or push to the repository the project builds from.")
        }
        out.expected = [VercelExpected(.deployment, wanted)]
        run.note("vercel: deploying the folder as \(wanted)")
        let changed = try await cli.deploy(production: request.production == true, project: nil, scope: route.team)
        guard let fresh = changed.deployment?.id else {
            out.problems.append(VercelProblem("read-back", "`vercel deploy` answered no deployment: `status` shows what is there."))
            return out
        }
        out.facts.did = "deployed"
        let record = try await watched(fresh, team: route.team, into: &out)
        let target = record.target ?? "preview"
        if target != wanted {
            out.problems.append(VercelProblem("target", "A \(wanted) was asked for and Vercel made \(fresh) a \(target) deployment\(target == "production" ? ": a project's first deployment goes to production" : "")."))
        }
        if record.readyState == "READY", !out.problems.contains(where: { $0.kind == "timeout" }) { out.made = [VercelMade(.deployment, target)] }
        keep(route)
        return out
    }

    /// `promote` and `rollback`: what production serves is pointed at a deployment. Only on the person's own words.
    func point() async throws -> VercelOutcome {
        var out = outcome()
        let verb = action == .promote ? "promote" : "rollback"
        let subject = try await subject(into: &out)
        let source = try await cli.inspect(subject.id, scope: subject.team)
        guard source.readyState == "READY" else {
            throw VercelError.call("\(source.id) is \((source.readyState ?? "not ready").lowercased()): only a ready deployment can be \(action == .promote ? "promoted" : "rolled back to"). `list` with `project` shows the ready ones.")
        }
        guard let project = out.facts.project ?? source.name else { return out }
        out.facts.project = project
        out.expected = [VercelExpected(.deployment, "production")]
        let changed = try await cli.point(verb, source.id, scope: subject.team)
        // Promoting a preview builds a new production deployment from it; anything else points production at once.
        let serving = changed.outcome == "accepted" ? (changed.deployment?.id ?? source.id) : source.id
        out.facts.did = action == .promote ? "promoted" : "rolled-back"
        let record = try await watched(serving, team: subject.team, from: subject.row, into: &out)
        let now = try await self.record(project, team: subject.team).targets?.production?.id
        if record.readyState == "READY", now == record.id {
            out.made = [VercelMade(.deployment, "production")]
            out.notes.insert("Production of \(project) now serves \(record.id)\(serving == source.id ? "" : ", built from \(source.id)").", at: 0)
        } else if !out.problems.contains(where: { ["timeout", "failed", "canceled"].contains($0.kind) }) {
            out.problems.append(VercelProblem("read-back", "Vercel accepted the \(verb), and production of \(project) serves \(now ?? "nothing"), not \(record.id): `status` shows where it stands."))
        }
        return out
    }

    /// Points a domain at a deployment. Only on the person's own words.
    func alias() async throws -> VercelOutcome {
        var out = outcome()
        guard let domain = request.domain, let deployment = request.deployment else { return out }
        let route = try await routed(needsProject: false, into: &out)
        let source = try await cli.inspect(deployment, scope: route.team)
        out.expected = [VercelExpected(.alias, domain)]
        try await cli.aliasSet(source.id, to: domain, scope: route.team)
        out.facts.did = "aliased"
        if let now = try await cli.found(domain, scope: route.team), now.id == source.id {
            out.facts.deployment = fact(now)
            out.made = [VercelMade(.alias, domain)]
            out.notes.append("\(domain) now points at \(source.id). When visitors see it is the domain's DNS to decide.")
        } else {
            out.problems.append(VercelProblem("read-back", "The CLI said \(domain) was pointed at \(source.id), and asking Vercel for \(domain) does not answer that deployment: `hosting` with `domain` shows where it points."))
        }
        return out
    }

    /// Takes a variable away. Only on the person's own words.
    func envRemove() async throws -> VercelOutcome {
        var out = outcome()
        guard let name = request.name else { return out }
        let route = try await routed(needsProject: true, into: &out)
        guard let project = route.project else { return out }
        let before = try await cli.envs(of: project, scope: route.team)
        guard before.contains(where: { $0.key == name }) else {
            throw VercelError.call("\(project) has no variable `\(name)`. Its variables: \(before.isEmpty ? "none" : Router.list(Array(Set(before.map(\.key))).sorted())).")
        }
        out.expected = [VercelExpected(.env, name)]
        if let targets = request.targets {
            for target in targets { _ = try await cli.envRemove(name, target: target, project: project, scope: route.team) }
        } else {
            _ = try await cli.envRemove(name, target: nil, project: project, scope: route.team)
        }
        let after = try await cli.envs(of: project, scope: route.team)
        out.facts.envs = after.map(Self.fact)
        out.facts.did = "removed"
        let left = after.filter { row in row.key == name && (request.targets.map { asked in !(Set(row.target?.values ?? []).isDisjoint(with: asked)) } ?? true) }
        if left.isEmpty {
            out.made = [VercelMade(.env, name, state: .removed)]
            out.notes.append("\(name) is removed from \(project)\(request.targets.map { " for " + $0.joined(separator: " and ") } ?? ""). A deployment built before keeps it until it is built again.")
        } else {
            out.problems.append(VercelProblem("read-back", "\(name) was removed, and Vercel still lists it for \(left.flatMap { $0.target?.values ?? [] }.joined(separator: ", ")): `env` shows what is there."))
        }
        return out
    }
}

extension Redactor {
    func clean(_ error: VercelError) -> VercelError {
        switch error {
        case .device(let reason): return .device(clean(reason))
        case .reach(let reason): return .reach(clean(reason))
        case .call(let reasons): return .call(reasons.map(clean))
        }
    }

    /// Every sentence and every line an answer carries, without the value. The facts that are names, ids and states
    /// are Vercel's own records of things that hold no value.
    func clean(_ outcome: VercelOutcome) -> VercelOutcome {
        var out = outcome
        out.notes = out.notes.map(clean)
        out.problems = out.problems.map { VercelProblem($0.kind, clean($0.text)) }
        out.facts.log = out.facts.log.map { $0.map(clean) }
        if var deployment = out.facts.deployment {
            deployment.reason = deployment.reason.map(clean)
            out.facts.deployment = deployment
        }
        if var live = out.facts.live {
            live.error = live.error.map(clean)
            if var health = live.health {
                health.says = health.says.map(clean)
                health.error = health.error.map(clean)
                live.health = health
            }
            out.facts.live = live
        }
        return out
    }
}
