import Foundation
@testable import VercelCore

extension VercelOutcome {
    /// Every way this answer, to a call that did `action`, breaks that action's own tables (`VercelAction+Declaration`),
    /// one sentence each; empty when it keeps them. The same rules Granite holds an answer to at the agent's door, here
    /// on every answer the core's own tests get back, so a key or a kind the declaration leaves out is caught where the
    /// run makes it.
    func breaks(_ action: VercelAction) -> [String] {
        var broken: [String] = []
        let name = action.rawValue
        if facts.action != name { broken.append("`action` is `\(facts.action)`, and the call did `\(name)`") }
        let encoded = (try? JSONEncoder().encode(facts)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        let own = Set(encoded.keys).subtracting([VercelFacts.CodingKeys.action.stringValue])
        let given = Set((action.gives + action.mayGive).map(\.stringValue))
        for key in own.subtracting(given).sorted() { broken.append("`\(key)` is not a key `\(name)` gives") }
        for key in action.gives.map(\.stringValue) where !own.contains(key) { broken.append("`\(name)` gives `\(key)`, and the answer carries none") }
        for kind in made.map(\.kind) + expected.map(\.kind) where !action.makes.contains(kind) {
            broken.append("a `\(kind.rawValue)` is made or expected, and `\(name)` makes \(action.makes.isEmpty ? "nothing" : action.makes.map(\.rawValue).joined(separator: ", "))")
        }
        if !action.acts, !paths.isEmpty { broken.append("`\(name)` looks, and the answer names \(paths.joined(separator: ", "))") }
        return broken
    }
}
