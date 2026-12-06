import Foundation

/// A CLI call that failed, read into whose it is to fix. The CLI says a refusal as a JSON document in non-interactive
/// mode (on standard output, or on standard error under `--json`) and as an `Error:` line otherwise; both are read.
enum CLIFailure {
    /// The CLI's own words for what went wrong: its document's message, else its `Error:` line, else its last line.
    static func said(_ result: CommandResult) -> (reason: String?, message: String, hint: String?, next: [String]) {
        var documents: [ErrorDocument] = []
        if let document = CLIText.decode(ErrorDocument.self, from: result.stdout), document.message != nil { documents.append(document) }
        for line in result.stderr.components(separatedBy: "\n") where line.hasPrefix("{") {
            if let document = try? JSONDecoder().decode(ErrorDocument.self, from: Data(line.utf8)), document.message != nil { documents.append(document) }
        }
        if let document = documents.first, let message = document.message {
            return (document.reason, message, document.hint, (document.next ?? []).compactMap(\.command))
        }
        let lines = (result.stderr + "\n" + result.stdout).components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("Learn More") && !$0.hasPrefix("<claude-code-hint") && !$0.hasPrefix("Vercel CLI") }
        for prefix in ["Error: ", "✗ ", "npm error "] {
            if let line = lines.first(where: { $0.hasPrefix(prefix) }) { return (nil, String(line.dropFirst(prefix.count)), nil, []) }
        }
        return (nil, lines.last ?? "it exited \(result.status) and said nothing", nil, [])
    }

    static func error(_ result: CommandResult, label: String, tool: String, token: Bool = false) -> VercelError {
        let (reason, message, hint, next) = said(result)
        let lower = message.lowercased()
        if ["login_required", "not_authorized"].contains(reason ?? "")
            || ["no existing credentials", "not logged in", "token is not valid", "login is not valid", "logged out"].contains(where: lower.contains) {
            return signedOut(tool: tool, token: token)
        }
        if result.status == 127 { return .device(message) }
        if lower.contains("unknown or unexpected option") {
            return .device("This Mac's Vercel CLI is too old for `\(label)` (\(message)): call `vercel` with {\"action\": \"setup\"} while the work is under way, which updates it with `npm i -g vercel@latest`, or run that in a terminal; then call again.")
        }
        if ["network_error", "rate_limited"].contains(reason ?? "") || lower.range(of: #"enotfound|econnre|etimedout|eai_again|fetch failed|socket hang up|getaddrinfo|network|\(5\d\d\)|e404|registry"#, options: .regularExpression) != nil {
            return .reach("Vercel could not be reached for `\(label)`: \(message). Check the network and try again in a minute.")
        }
        var sentence = "Vercel's CLI refused `\(label)`: \(message)"
        if !sentence.hasSuffix(".") { sentence += "." }
        if let hint { sentence += " " + hint }
        if let first = next.first { sentence += " It suggests `\(first)`." }
        return .call(sentence)
    }

    /// Nobody signed in, or the host's token refused: `login` is the fix, the agent's to start and the person's to finish.
    static func signedOut(tool: String, token: Bool = false) -> VercelError {
        if token {
            return .reach("Vercel refused the `\(VercelCLI.tokenName)` the host holds for this agent: it may have expired or been revoked. Call `vercel` with {\"action\": \"login\"} to ask the person for a new one (made at \(VercelCLI.tokenPage)), then call again. Never ask for it in the chat.")
        }
        return .reach("Not signed in to Vercel on this Mac: call `vercel` with {\"action\": \"login\"}, which starts the CLI's sign-in and answers the page the person opens to approve it, or run `\(tool) login` in a terminal and approve it in the browser; then call again. Never ask the person for a password or a token in the chat.")
    }
}
