import Foundation

/// What a call can name. The looks change nothing and run in every phase; the acts change something on Vercel or in
/// the folder and run only where a host's work may change things; four of the acts run only on the person's own words.
public enum VercelAction: String, CaseIterable, Codable, Sendable {
    // Looks.
    case whoami, status, route, watch, inspect, logs, env, list, usage, hosting
    // Acts.
    case link
    case envSet = "env-set"
    case redeploy, retrigger, deploy
    // Acts on the person's own words only.
    case promote, rollback, alias
    case envRm = "env-rm"

    public var acts: Bool {
        switch self {
        case .whoami, .status, .route, .watch, .inspect, .logs, .env, .list, .usage, .hosting: return false
        case .link, .envSet, .redeploy, .retrigger, .deploy, .promote, .rollback, .alias, .envRm: return true
        }
    }

    /// Changes what visitors get, or takes something away: the person's own request has to say it.
    public var needsWords: Bool { [.promote, .rollback, .alias, .envRm].contains(self) }
}

/// The moment of a host's work a call is made in, as the host says it. The core's own word for it, so the core needs
/// no Granite: the agent maps the host's phase onto it by name.
public enum VercelMoment: String, Sendable, CaseIterable {
    case sourcing, strategizing, craft, test

    /// Where nothing may change: every call only looks.
    public var quiet: Bool { self == .sourcing || self == .strategizing }

    /// What a call that names no action does in this moment.
    public var action: VercelAction {
        switch self {
        case .sourcing, .craft: return .status
        case .strategizing: return .route
        case .test: return .watch
        }
    }

    var said: String {
        switch self {
        case .sourcing: return "the turn is still gathering what its answer stands on"
        case .strategizing: return "the turn is still writing its plan"
        case .craft: return "the turn is doing its work"
        case .test: return "the turn is checking its work"
        }
    }
}
