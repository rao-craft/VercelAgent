import Foundation

/// The actions that run only on the person's own words. A model writes a call; it does not write what the person asked,
/// which the host hands over beside the call. So what is live for visitors is changed, and a variable is taken away,
/// only when the person's own request says so.
public enum Words {
    /// Nil when the ask says to do it; else the sentence that refuses the call.
    public static func refusal(for action: VercelAction, ask: String?, name: String?, domain: String?) -> String? {
        let lower = (ask ?? "").lowercased()
        let said = words(lower)
        switch action {
        case .promote:
            return asks(said, ["promot"]) ? nil : sentence("promote", "changes which deployment visitors get", "to promote it")
        case .rollback:
            return asks(said, ["rollback"], phrases: [["roll", "back"], ["roll", "it", "back"], ["rolled", "back"], ["rolling", "back"]]) ? nil
                : sentence("rollback", "changes which deployment visitors get", "to roll back")
        case .alias:
            let named = domain.map { lower.contains($0.lowercased()) } ?? false
            return asks(said, ["alias", "domain", "point"]) && named ? nil
                : sentence("alias", "points a domain at another deployment", "to point the domain, naming \(domain.map { "`\($0)`" } ?? "it")")
        case .envRm:
            let named = name.map { lower.contains($0.lowercased()) } ?? false
            return asks(said, ["remov", "delet", "unset", "drop"], phrases: [["get", "rid"], ["take", "out"], ["take", "it", "out"]]) && named ? nil
                : sentence("env-rm", "takes a variable away from every deployment built after it", "to remove it, naming \(name.map { "`\($0)`" } ?? "the variable")")
        default:
            return nil
        }
    }

    /// Whether the person's own message asks to be told once something is live, rather than where it stands: "let me
    /// know when it is live", "wait until it is ready", "watch the deploy", "tell me once it's up". "Is the last push
    /// live yet?" asks where it stands, and "don't wait for it" asks for no wait.
    public static func asksToWait(_ ask: String?) -> Bool {
        asks(words((ask ?? "").lowercased()), ["wait", "watch", "until", "till", "notif"],
             phrases: [["let", "me", "know"], ["tell", "me", "when"], ["tell", "me", "once"], ["ping", "me"]])
    }

    /// The ask's words, lowercased: letters and digits, so "don't" is `don`, `t`.
    static func words(_ lower: String) -> [String] {
        lower.split { !($0.isLetter || $0.isNumber) }.map(String.init)
    }

    /// Whether the ask says one of the words (by its stem) or phrases, somewhere it is not said as a thing NOT to do.
    /// "Promote it" asks; "do not promote it" and "don't promote" do not; "don't roll back, promote it" asks to promote.
    static func asks(_ said: [String], _ stems: [String], phrases: [[String]] = []) -> Bool {
        for index in said.indices {
            let stem = stems.contains { said[index].hasPrefix($0) }
            let phrase = phrases.contains { $0.count <= said.count - index && Array(said[index..<index + $0.count]) == $0 }
            if (stem || phrase), !negated(said, before: index) { return true }
        }
        return false
    }

    /// Whether the word at `index` is told not to be done: "not", "never" or "without" right before it, "not to"
    /// before it, or a shortened "n't" ("don't", "won't", "shouldn't").
    static func negated(_ said: [String], before index: Int) -> Bool {
        guard index >= 1 else { return false }
        let one = said[index - 1]
        let two = index >= 2 ? said[index - 2] : ""
        if ["not", "never", "without", "dont", "wont", "cannot"].contains(one) { return true }
        if one == "t", ["don", "won", "shouldn", "mustn", "can", "didn", "doesn", "wouldn"].contains(two) { return true }
        if ["to", "ever", "yet"].contains(one), ["not", "never"].contains(two) { return true }
        return false
    }

    static func sentence(_ action: String, _ does: String, _ wanted: String) -> String {
        "`\(action)` \(does), so it runs only on the person's own words: their request has to say \(wanted). It does not, so nothing was done: tell them what it would do and let them ask for it."
    }
}
