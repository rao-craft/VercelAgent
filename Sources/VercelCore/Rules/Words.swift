import Foundation

/// The actions that run only on the person's own words. A model writes a call; it does not write what the person asked,
/// which the host hands over beside the call. So what is live for visitors is changed, and a variable is taken away,
/// only when the person's own request says so.
public enum Words {
    /// Nil when the ask says to do it; else the sentence that refuses the call.
    public static func refusal(for action: VercelAction, ask: String?, name: String?, domain: String?) -> String? {
        let said = (ask ?? "").lowercased()
        func has(_ words: [String]) -> Bool { words.contains(where: said.contains) }
        switch action {
        case .promote:
            return has(["promote", "promotion"]) ? nil : sentence("promote", "changes which deployment visitors get", "to promote it")
        case .rollback:
            return has(["roll back", "rollback", "roll it back", "rolled back"]) ? nil : sentence("rollback", "changes which deployment visitors get", "to roll back")
        case .alias:
            let named = domain.map { said.contains($0.lowercased()) } ?? false
            return has(["alias", "domain", "point "]) && named ? nil
                : sentence("alias", "points a domain at another deployment", "to point the domain, naming \(domain.map { "`\($0)`" } ?? "it")")
        case .envRm:
            let named = name.map { said.contains($0.lowercased()) } ?? false
            return has(["remove", "delete", "unset", "drop", "get rid", "take out"]) && named ? nil
                : sentence("env-rm", "takes a variable away from every deployment built after it", "to remove it, naming \(name.map { "`\($0)`" } ?? "the variable")")
        default:
            return nil
        }
    }

    static func sentence(_ action: String, _ does: String, _ wanted: String) -> String {
        "`\(action)` \(does), so it runs only on the person's own words: their request has to say \(wanted). It does not, so nothing was done: tell them what it would do and let them ask for it."
    }
}
