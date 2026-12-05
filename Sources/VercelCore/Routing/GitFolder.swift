import Foundation

/// A repository's address as a host knows it: which host, whose, and its name.
public struct GitRemote: Sendable, Equatable {
    /// `github`, `gitlab`, `bitbucket`, or the host's own name.
    public var kind: String
    public var owner: String
    public var name: String

    public var path: String { "\(owner)/\(name)" }

    /// Reads `https://github.com/owner/name.git`, `git@github.com:owner/name.git` and `ssh://git@github.com/owner/name`.
    public init?(address: String) {
        var rest = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rest.isEmpty else { return nil }
        if let scheme = rest.range(of: "://") { rest = String(rest[scheme.upperBound...]) }
        if let at = rest.firstIndex(of: "@"), !rest[..<at].contains("/") { rest = String(rest[rest.index(after: at)...]) }
        rest = rest.replacingOccurrences(of: ":", with: "/")
        var parts = rest.split(separator: "/").map(String.init)
        guard parts.count >= 3 else { return nil }
        let host = parts.removeFirst().lowercased()
        var name = parts.removeLast()
        if name.hasSuffix(".git") { name.removeLast(4) }
        kind = ["github", "gitlab", "bitbucket"].first(where: host.contains) ?? host
        owner = parts.joined(separator: "/")
        self.name = name
    }

    /// The key Vercel writes a pushed commit under in a deployment's `meta`.
    public var commitKey: String { (["gitlab", "bitbucket"].contains(kind) ? kind : "github") + "CommitSha" }
}

/// The folder's own git facts, and the one thing `retrigger` writes: an empty commit on the branch the folder is on.
public struct GitFolder: Sendable {
    public let runner: any CommandRunning
    public let finder: ToolFinder
    public let directory: String?

    public init(runner: any CommandRunning, finder: ToolFinder, directory: String?) {
        self.runner = runner; self.finder = finder; self.directory = directory
    }

    /// One git call in the folder; nil when there is no folder or no git.
    func git(_ words: [String], seconds: Double = 30) async -> CommandResult? {
        guard let directory, let git = finder.find("git") else { return nil }
        return await runner.run(Command(label: "git " + words.joined(separator: " "), executable: git, arguments: words, directory: directory, seconds: seconds))
    }

    func line(_ words: [String]) async -> String? {
        guard let result = await git(words), result.status == 0 else { return nil }
        let text = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    public func head() async -> String? { await line(["rev-parse", "HEAD"]) }

    /// A commit said short, or by a branch's name, as its full hash.
    public func full(_ commit: String) async -> String? { await line(["rev-parse", "--verify", "--quiet", commit + "^{commit}"]) }

    public func branch() async -> String? { await line(["symbolic-ref", "--short", "-q", "HEAD"]) }

    /// The remote the branch pushes to: its upstream's, else `origin`.
    public func remoteName() async -> String {
        guard let branch = await branch(), let name = await line(["config", "--get", "branch.\(branch).remote"]) else { return "origin" }
        return name
    }

    /// PIN: the address as the folder's config writes it, not as `insteadOf` rewrites it: the repository's name on its
    /// host is what a Vercel project is connected to.
    public func remote() async -> GitRemote? {
        guard let address = await line(["config", "--get", "remote.\(await remoteName()).url"]) else { return nil }
        return GitRemote(address: address)
    }

    /// Whether a remote branch holds the commit; nil when the folder cannot say.
    public func isPushed(_ commit: String) async -> Bool? {
        guard let result = await git(["branch", "-r", "--contains", commit]), result.status == 0 else { return nil }
        return !result.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// An empty commit on the head: the same tree, one parent. It is made beside the index, so what is staged and what
    /// is edited stay exactly as they are.
    func emptyCommit(_ message: String, branch: String, head: String) async -> String? {
        guard let made = await line(["commit-tree", head + "^{tree}", "-p", head, "-m", message]),
              let moved = await git(["update-ref", "-m", "vercel: retrigger", "refs/heads/" + branch, made, head]), moved.status == 0 else { return nil }
        return made
    }

    func push(_ remote: String, branch: String) async -> CommandResult? {
        await git(["push", remote, "refs/heads/\(branch):refs/heads/\(branch)"], seconds: 120)
    }

    func remoteHead(_ remote: String, branch: String) async -> String? {
        await line(["ls-remote", remote, "refs/heads/" + branch])?.split(whereSeparator: \.isWhitespace).first.map(String.init)
    }
}
