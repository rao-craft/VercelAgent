import Foundation

/// A secret the host handed a call, by its name (`VERCEL_TOKEN`), with its value: put into one CLI process's
/// environment and nowhere else, and said everywhere by its name.
///
/// PIN: NEVER SAID (2026-12-06). Printing, dumping or comparing a command in a failed test says `[secret NAME]`; a
/// sentence the call answers has the value said the same way (`redactor`), so a CLI that echoes it cannot put it in an
/// answer, a note or a refusal.
public struct HeldSecret: Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// Its name, as the CLI reads it from its environment.
    public let name: String
    let value: String

    /// Nil when the host holds no value by that name.
    public init?(_ name: String, _ value: String?) {
        guard let value, !value.isEmpty else { return nil }
        self.name = name
        self.value = value
    }

    /// Takes the value out of anything about to be said, in Granite's words for a withheld secret.
    public var redactor: Redactor { Redactor([value], as: "[secret \(name)]") }

    public var description: String { "[secret \(name)]" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: ["name": name], displayStyle: .struct) }
}
