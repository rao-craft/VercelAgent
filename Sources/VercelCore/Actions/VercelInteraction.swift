import Foundation

/// What an answer asks the person to do, in the core's words: the agent says each as Granite's `AgentInteraction`.
public enum VercelInteraction: Sendable, Equatable {
    /// Open `url` and approve the CLI's sign-in there; `code` is the one the page shows, to check it is this one.
    case signin(url: String, code: String?)
    /// Enter a Vercel token into the host, kept as the secret `VercelCLI.tokenName`: the agent never sees it in a call.
    case token
}
