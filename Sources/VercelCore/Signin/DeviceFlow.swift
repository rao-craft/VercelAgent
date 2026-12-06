import Foundation

/// The page and the code a CLI's sign-in gave, read from what it printed.
///
/// PIN: THE SHAPE IS READ, NOT SEEN (2026-12-06). Vercel's CLI (68.6.0) starts an OAuth device flow and, with no
/// terminal to draw a link in, prints `Visit <verification_uri_complete>`: the page with the code in its `user_code`
/// parameter. With a terminal it prints `Visit <host/path> and enter <CODE>`. Both are read here; the real `vercel login`
/// was never run, so the format comes from the CLI's own source, and a page is taken only when it looks like a sign-in's
/// (a `user_code`, a `device` path, or the word `Visit` before it), never a `Learn More` link of an error.
public struct DeviceFlow: Sendable, Equatable {
    public var url: String
    public var code: String?

    public init(url: String, code: String?) { self.url = url; self.code = code }

    /// Nil when the text holds no sign-in page yet.
    public init?(_ printed: String) {
        let text = Self.plain(printed)
        var found: [(url: String, visited: Bool)] = []
        let pattern = try! NSRegularExpression(pattern: #"https?://[^\s<>"'`\x{00}-\x{1F}]+"#)
        for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text) else { continue }
            var url = String(text[range])
            while let last = url.last, ".,;:)]".contains(last) { url.removeLast() }
            let before = text[text.startIndex..<range.lowerBound].suffix(12).lowercased()
            found.append((url, before.contains("visit")))
        }
        let signin = found.first { $0.url.contains("user_code=") || $0.url.lowercased().contains("/device") } ?? found.first { $0.visited }
        // A page said as a bare host after `Visit` (a terminal's link text) is the same page over https.
        let bare = text.range(of: #"(?i)\bvisit\s+([a-z0-9-]+(\.[a-z0-9-]+)+/[^\s<>"'`]*)"#, options: .regularExpression).map { range -> String in
            var host = String(text[range].split(whereSeparator: \.isWhitespace).last ?? "")
            while let last = host.last, ".,;:)]".contains(last) { host.removeLast() }
            return host
        }
        guard let url = signin?.url ?? bare.map({ "https://" + $0 }) else { return nil }
        self.url = url
        let query = URLComponents(string: url)?.queryItems?.first { $0.name == "user_code" }?.value
        let said = text.range(of: #"\b[A-Z0-9]{4}-[A-Z0-9]{4}\b"#, options: .regularExpression).map { String(text[$0]) }
        code = query.flatMap { $0.isEmpty ? nil : $0 } ?? said
    }

    /// The text without a terminal's colours, and its links said as their addresses.
    static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: #"\x{1B}\]8;[^;\x{1B}\x{07}]*;([^\x{1B}\x{07}]*)(\x{1B}\\|\x{07})"#, with: "$1 ", options: .regularExpression)
            .replacingOccurrences(of: #"\x{1B}\[[0-9;?]*[A-Za-z]"#, with: "", options: .regularExpression)
    }
}
