import Foundation

/// The CLI's login, as `login` found or left it. A page and a code, never a token.
public struct LoginFact: Codable, Sendable, Equatable {
    /// `signed-in`; `waiting` (a sign-in the person has not approved yet); `starting` (the CLI has not given its page
    /// yet); `signed-out` (no sign-in could be started, or the token was refused).
    public var state: String
    /// How: `cli` (the CLI's own login), `token` (the token the host holds), `browser` (a sign-in under way).
    public var via: String?
    /// The page the person opens to approve the sign-in.
    public var url: String?
    /// The code that page shows. Short-lived, and not a credential.
    public var code: String?
    /// When the sign-in under way started.
    public var started: String?

    public init(state: String, via: String? = nil, url: String? = nil, code: String? = nil, started: String? = nil) {
        self.state = state; self.via = via; self.url = url; self.code = code; self.started = started
    }
}
