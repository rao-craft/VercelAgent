import Foundation

/// A field of a call, by the name a model writes it with: what an action reads and requires is said in these.
public enum VercelField: String, CaseIterable, Sendable {
    case project, team, commit, deployment, name, targets, from, production, path, domain, limit, seconds, create
}
