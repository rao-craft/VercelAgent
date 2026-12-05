import Foundation

/// Why a call was not answered, by whose it is to fix. Every sentence names its fix.
///
/// - `device`: this Mac lacks something the call needs (the CLI, npx, a CLI new enough).
/// - `reach`: Vercel could not be reached as this person: not signed in, the network, a call that gave no answer.
/// - `call`: the call cannot be honoured as written: which team, which project, a missing field, a phase in which
///   nothing may change, an action that needs the person's own words.
public enum VercelError: Error, Equatable, Sendable, CustomStringConvertible {
    case device(String)
    case reach(String)
    case call([String])

    public static func call(_ reason: String) -> VercelError { .call([reason]) }

    public var reasons: [String] {
        switch self {
        case .device(let reason), .reach(let reason): return [reason]
        case .call(let reasons): return reasons
        }
    }

    public var description: String { reasons.joined(separator: " ") }
}
