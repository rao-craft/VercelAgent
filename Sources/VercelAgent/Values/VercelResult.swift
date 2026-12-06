import Foundation
import GraniteAgents
import VercelCore

/// What a call answers: the keys of `granite-answer/1` (the files it wrote, its notes, what it made, was asked for
/// and could only do in part, what it asks the person to do) and beside them the agent's own facts, flat in one object.
public struct VercelResult: AgentAnswer, Equatable {
    /// The files the call wrote in the host's folder: a link's `.vercel/project.json`, and `.gitignore` when the link
    /// added its line. Everything else the agent does is on Vercel, and writes no file.
    public var paths: [String]
    public var notes: [String]
    public var made: [AgentMade]
    public var expected: [AgentExpected]
    public var problems: [AgentProblem]
    /// A sign-in for the person to approve (`signin`), or a token for them to enter into the host (`secret`, by name).
    public var interactions: [AgentInteraction]
    /// The agent's own keys: who, where, which deployment, what the live address answered.
    public var facts: VercelFacts

    public init(_ outcome: VercelOutcome) {
        paths = outcome.paths
        notes = outcome.notes
        made = outcome.made.map(Self.made)
        expected = outcome.expected.map { AgentExpected(kind: $0.kind.rawValue, name: $0.name) }
        problems = outcome.problems.map { AgentProblem(kind: $0.kind, text: $0.text) }
        interactions = outcome.interactions.map(Self.interaction)
        facts = outcome.facts
    }

    /// What the core asks the person, in the standard's words. A token is asked for by its name alone: the answer
    /// never holds one.
    static func interaction(_ asked: VercelInteraction) -> AgentInteraction {
        switch asked {
        case .signin(let url, let code): return .signin(url: url, code: code, title: "Sign in to Vercel")
        case .token: return .secret(VercelAgent.token, title: "Vercel token")
        }
    }

    /// PIN: A THING MADE ON VERCEL IS SAID AS `unchanged`. `granite-answer/1` has four states and each is about a
    /// file: `written` and `rewritten` must name a path among `paths`. A deployment, a variable, a pushed commit and
    /// an alias are made on Vercel and have no file, and the CLI `setup` installs and the sign-in `login` reads back
    /// are this Mac's, outside the host's folder, so the only state the standard lets them carry is the one that says
    /// no file of the host's changed. What happened to them is in the answer's own `did`. This is the one place
    /// that mapping lives, so it changes here when the standard gains a state for things made elsewhere.
    static func made(_ made: VercelMade) -> AgentMade {
        switch made.state {
        case .written: return AgentMade(kind: made.kind.rawValue, name: made.name, path: made.path, state: .written)
        case .rewritten: return AgentMade(kind: made.kind.rawValue, name: made.name, path: made.path, state: .rewritten)
        case .unchanged: return AgentMade(kind: made.kind.rawValue, name: made.name, path: made.path, state: .unchanged)
        case .removed: return AgentMade(kind: made.kind.rawValue, name: made.name, path: made.path, state: .removed)
        case .remote: return AgentMade(kind: made.kind.rawValue, name: made.name, path: nil, state: .unchanged)
        }
    }

    private enum Keys: String, CodingKey { case paths, notes, made, expected, problems, interactions }

    public init(from decoder: Decoder) throws {
        let keyed = try decoder.container(keyedBy: Keys.self)
        paths = try keyed.decode([String].self, forKey: .paths)
        notes = try keyed.decodeIfPresent([String].self, forKey: .notes) ?? []
        made = try keyed.decodeIfPresent([AgentMade].self, forKey: .made) ?? []
        expected = try keyed.decodeIfPresent([AgentExpected].self, forKey: .expected) ?? []
        problems = try keyed.decodeIfPresent([AgentProblem].self, forKey: .problems) ?? []
        interactions = try keyed.decodeIfPresent([AgentInteraction].self, forKey: .interactions) ?? []
        facts = try VercelFacts(from: decoder)
    }

    public func encode(to encoder: Encoder) throws {
        try facts.encode(to: encoder)
        var keyed = encoder.container(keyedBy: Keys.self)
        try keyed.encode(paths, forKey: .paths)
        try keyed.encode(notes, forKey: .notes)
        try keyed.encode(made, forKey: .made)
        try keyed.encode(expected, forKey: .expected)
        try keyed.encode(problems, forKey: .problems)
        if !interactions.isEmpty { try keyed.encode(interactions, forKey: .interactions) }
    }

    /// Craft passes a tool's answer on up to 30,000 characters; the answer keeps well under it, so nothing is cut
    /// mid-word. The lists that can grow long are halved, longest first, until it fits, each said in `problems`.
    public static let limit = 20_000

    public func fitted(to limit: Int = VercelResult.limit) -> VercelResult {
        var result = self
        var trimmed: [String] = []
        while result.size > limit {
            let sizes = [("log", result.facts.log?.count ?? 0), ("deployments", result.facts.deployments?.count ?? 0), ("projects", result.facts.projects?.count ?? 0),
                         ("envs", result.facts.envs?.count ?? 0), ("usage", result.facts.usage?.count ?? 0), ("functions", result.facts.functions?.count ?? 0)]
            guard let longest = sizes.max(by: { $0.1 < $1.1 }), longest.1 > 1 else { break }
            let keep = longest.1 / 2
            switch longest.0 {
            case "log": result.facts.log = result.facts.log.map { Array($0.suffix(keep)) }
            case "deployments": result.facts.deployments = result.facts.deployments.map { Array($0.prefix(keep)) }
            case "projects": result.facts.projects = result.facts.projects.map { Array($0.prefix(keep)) }
            case "envs": result.facts.envs = result.facts.envs.map { Array($0.prefix(keep)) }
            case "usage": result.facts.usage = result.facts.usage.map { Array($0.prefix(keep)) }
            default: result.facts.functions = result.facts.functions.map { Array($0.prefix(keep)) }
            }
            if !trimmed.contains(longest.0) { trimmed.append(longest.0) }
        }
        if !trimmed.isEmpty {
            result.problems.append(AgentProblem(kind: "trim", text: "\(trimmed.map { "`\($0)`" }.joined(separator: ", ")) \(trimmed.count == 1 ? "was" : "were") shortened to fit the answer: ask again with a smaller `limit`, or for one project."))
        }
        return result
    }

    var size: Int { (try? JSONEncoder().encode(self).count) ?? 0 }
}
