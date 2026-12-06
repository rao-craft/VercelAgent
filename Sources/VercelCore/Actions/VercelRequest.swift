import Foundation

/// One call: what the model wrote, and beside it what the host said (its folder, the person's words, the moment of its
/// work, the folder it keeps for the agent).
public struct VercelRequest: Sendable, Equatable {
    public var action: VercelAction?
    public var project: String?
    public var team: String?
    public var commit: String?
    public var deployment: String?
    public var name: String?
    public var targets: [String]?
    public var from: String?
    public var production: Bool?
    public var path: String?
    public var domain: String?
    public var limit: Int?
    public var seconds: Double?
    public var create: Bool?

    public var directory: String?
    public var ask: String?
    public var moment: VercelMoment?
    public var support: String?

    public init(action: VercelAction? = nil, project: String? = nil, team: String? = nil, commit: String? = nil, deployment: String? = nil,
                name: String? = nil, targets: [String]? = nil, from: String? = nil, production: Bool? = nil, path: String? = nil,
                domain: String? = nil, limit: Int? = nil, seconds: Double? = nil, create: Bool? = nil,
                directory: String? = nil, ask: String? = nil, moment: VercelMoment? = nil, support: String? = nil) {
        self.action = action; self.project = project; self.team = team; self.commit = commit; self.deployment = deployment
        self.name = name; self.targets = targets; self.from = from; self.production = production; self.path = path
        self.domain = domain; self.limit = limit; self.seconds = seconds; self.create = create
        self.directory = directory; self.ask = ask; self.moment = moment; self.support = support
    }

    /// The action the call names, else its moment's, else where the site stands.
    public var resolved: VercelAction { action ?? moment?.action ?? .status }

    /// The call with only `fields` of its own, and all the host said: what an action does not read, it is not handed.
    public func reading(_ fields: [VercelField]) -> VercelRequest {
        var kept = VercelRequest(action: action, directory: directory, ask: ask, moment: moment, support: support)
        for field in fields {
            switch field {
            case .project: kept.project = project
            case .team: kept.team = team
            case .commit: kept.commit = commit
            case .deployment: kept.deployment = deployment
            case .name: kept.name = name
            case .targets: kept.targets = targets
            case .from: kept.from = from
            case .production: kept.production = production
            case .path: kept.path = path
            case .domain: kept.domain = domain
            case .limit: kept.limit = limit
            case .seconds: kept.seconds = seconds
            case .create: kept.create = create
            }
        }
        return kept
    }

    /// Whether the call gave `field`.
    public func gives(_ field: VercelField) -> Bool { reading([field]) != reading([]) }

    /// The call as a model would write it again: its fields in a fixed order, the action named. A value never rides a
    /// call, so there is none to leave out.
    func written(as action: VercelAction) -> String {
        var parts = ["\"action\": \"\(action.rawValue)\""]
        func add(_ key: String, _ value: String?) { if let value { parts.append("\"\(key)\": \"\(value)\"") } }
        add("team", team); add("project", project); add("deployment", deployment); add("commit", commit); add("name", name)
        if let targets { parts.append("\"targets\": [" + targets.map { "\"\($0)\"" }.joined(separator: ", ") + "]") }
        add("from", from); add("domain", domain); add("path", path)
        if let production { parts.append("\"production\": \(production)") }
        if let create { parts.append("\"create\": \(create)") }
        return "{" + parts.joined(separator: ", ") + "}"
    }
}
