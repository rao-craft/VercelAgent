//  WHAT: What each action reads, requires, makes and gives, as the run does it: the fields a call hands it, those a call
//        that names it must give, the kinds an acting answer makes and expects, and the keys every answer of it carries
//        or may carry. The run reads these tables; the agent declares them to its host as they are.
//  PIN:  ONE TABLE (2026-12-06). The run hands an action only the fields it `reads` (`VercelRequest.reading`) and refuses
//        a call that leaves out one it `requires` from this same list (`Fields`), so what the agent declares of a call's
//        fields is what the run does with them. The kinds and keys are held to every answer: in the core's tests, and by
//        Granite at the door each call passes.

import Foundation

extension VercelAction {
    /// The fields of a call it reads, in their own order; the run hands it no other.
    public var reads: [VercelField] {
        let read: [VercelField]
        switch self {
        case .whoami, .setup, .login: read = []
        case .status: read = [.project, .team, .limit, .path]
        case .route, .env: read = [.project, .team]
        case .watch: read = [.project, .team, .commit, .deployment, .path, .limit, .seconds]
        case .inspect: read = [.project, .team, .commit, .deployment]
        case .logs: read = [.project, .team, .commit, .deployment, .limit]
        case .list: read = [.project, .team, .commit, .production, .limit]
        case .usage: read = [.project, .team, .limit]
        case .hosting: read = [.project, .team, .domain]
        case .link: read = [.project, .team, .create]
        case .envSet: read = [.project, .team, .name, .targets, .from, .path, .limit, .seconds]
        case .redeploy: read = [.project, .team, .commit, .deployment, .production, .path, .limit, .seconds]
        case .retrigger: read = [.project, .team, .path, .limit, .seconds]
        case .deploy: read = [.project, .team, .production, .path, .limit, .seconds]
        case .promote, .rollback: read = [.project, .team, .commit, .deployment, .path, .limit, .seconds]
        case .alias: read = [.project, .team, .deployment, .domain]
        case .envRm: read = [.project, .team, .name, .targets]
        }
        return VercelField.allCases.filter(read.contains)
    }

    /// The fields a call that names it must give, each with what it is for, in the order a refusal says them: a call
    /// that leaves one out is refused before anything runs.
    public var required: KeyValuePairs<VercelField, String> {
        switch self {
        case .envSet:
            return [.name: "the variable to set.",
                    .from: "a file that holds the value (its `NAME=` line, or its whole text) or the name of an environment variable. A value never rides a call."]
        case .envRm: return [.name: "the variable to remove."]
        case .alias: return [.domain: "the address to point.", .deployment: "the deployment the domain is pointed at, by its id or address."]
        case .rollback: return [.deployment: "the earlier deployment to go back to (`list` with `project` shows them)."]
        case .whoami, .status, .route, .watch, .inspect, .logs, .env, .list, .usage, .hosting, .link, .redeploy, .retrigger, .deploy, .promote,
             .setup, .login:
            return [:]
        }
    }

    /// The kinds its answer makes and expects; an action that only looks makes nothing.
    public var makes: [VercelMade.Kind] {
        switch self {
        case .link: return [.link]
        case .envSet: return [.env, .deployment]
        case .redeploy, .deploy, .promote, .rollback: return [.deployment]
        case .retrigger: return [.commit, .deployment]
        case .alias: return [.alias]
        case .envRm: return [.env]
        case .setup: return [.cli]
        case .whoami, .status, .route, .watch, .inspect, .logs, .env, .list, .usage, .hosting, .login: return []
        }
    }

    /// The keys of its own every answer of it carries, never null: those set on every way it answers.
    public var gives: [VercelFacts.CodingKeys] {
        let keys: [VercelFacts.CodingKeys]
        switch self {
        case .whoami: keys = [.user, .teams]
        case .status, .watch, .list, .redeploy, .promote, .rollback: keys = [.user]
        case .route: keys = [.user, .teams, .needsWord]
        case .inspect: keys = [.user, .deployment, .functions]
        case .logs: keys = [.user, .deployment, .log]
        case .env: keys = [.user, .project, .envs]
        case .usage: keys = [.user, .usage]
        case .hosting: keys = [.user, .hosting]
        case .link: keys = [.did, .user, .team, .project, .linked]
        case .envSet, .envRm: keys = [.did, .user, .project, .envs]
        case .retrigger: keys = [.did, .user, .project, .branch, .commit, .pushed]
        case .deploy: keys = [.user, .project]
        case .alias: keys = [.did, .user]
        case .setup: keys = []
        case .login: keys = [.did, .login]
        }
        return VercelFacts.CodingKeys.allCases.filter(keys.contains)
    }

    /// The keys of its own an answer of it carries only for some folders, calls or states of a project: the route it
    /// found, a deployment it watched to its end, what the live address answered.
    public var mayGive: [VercelFacts.CodingKeys] {
        let routed: [VercelFacts.CodingKeys] = [.team, .project, .route]
        let watched: [VercelFacts.CodingKeys] = [.deployment, .live, .log, .waited]
        let keys: [VercelFacts.CodingKeys]
        switch self {
        case .whoami: keys = [.team]
        case .status: keys = routed + [.linked, .teams, .repository, .productionBranch, .branch, .commit, .pushed, .deployment, .deployments, .live]
        case .route: keys = routed + [.repository, .productionBranch, .pushDeploys, .branch, .envs]
        case .watch: keys = routed + watched + [.commit, .pushed]
        case .inspect, .logs, .hosting: keys = routed
        case .env, .envRm: keys = [.team, .route]
        case .link: keys = [.route]
        case .list: keys = routed + [.teams, .deployments, .projects]
        case .usage: keys = routed + [.teams]
        case .envSet, .retrigger: keys = [.team, .route] + watched
        case .redeploy, .promote, .rollback: keys = [.did] + routed + watched
        case .deploy: keys = [.did, .team, .route] + watched
        case .alias: keys = routed + [.deployment]
        case .setup: keys = [.did, .cli]
        case .login: keys = [.user, .team, .teams]
        }
        return VercelFacts.CodingKeys.allCases.filter(keys.contains)
    }
}
