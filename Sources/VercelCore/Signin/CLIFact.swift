import Foundation

/// Vercel's CLI on this Mac, as `setup` found or left it.
public struct CLIFact: Codable, Sendable, Equatable {
    /// How a call starts it: `vercel`, or `npx --yes vercel@latest` while it is not installed.
    public var tool: String
    /// What `--version` said.
    public var version: String?
    /// Where it is.
    public var path: String?

    public init(tool: String, version: String? = nil, path: String? = nil) { self.tool = tool; self.version = version; self.path = path }
}
