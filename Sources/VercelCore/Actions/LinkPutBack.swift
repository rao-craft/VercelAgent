import Foundation

/// What linking changes beside the link, put back. `vercel link` writes a token line into `.env.local` (making the
/// file when it is not there) and then `.env*` into `.gitignore`: a file the project may read as its own settings, and
/// an ignore rule that hides every env file from git. Neither was asked for. So the two files are read before the
/// link and put back after it: `.env.local` exactly as it was (gone, when it was not there), `.gitignore` without the
/// `.env*` line the link added.
///
/// PIN: THE `.vercel` LINE STAYS. The link itself (`.vercel/`) is this Mac's and must not be committed, so the one
/// line that ignores it is kept: it is the link's own, not a change beside it.
struct LinkPutBack {
    static let watched = [".vercel/project.json", ".vercel/README.txt", ".gitignore", ".env.local"]

    let directory: String
    let before: [String: Data]
    let envMode: Int?

    init(directory: String) {
        self.directory = directory
        var before: [String: Data] = [:]
        for name in Self.watched { before[name] = FileManager.default.contents(atPath: Self.path(name, in: directory)) }
        self.before = before
        envMode = ((try? FileManager.default.attributesOfItem(atPath: Self.path(".env.local", in: directory)))?[.posixPermissions] as? NSNumber)?.intValue
    }

    static func path(_ name: String, in directory: String) -> String { (directory as NSString).appendingPathComponent(name) }

    /// Puts both files back; answers a sentence for each thing it undid.
    func restore() throws -> [String] {
        var said: [String] = []
        let env = Self.path(".env.local", in: directory)
        let now = FileManager.default.contents(atPath: env)
        if now != before[".env.local"] {
            if let was = before[".env.local"] {
                try was.write(to: URL(fileURLWithPath: env), options: .atomic)
                if let envMode { try FileManager.default.setAttributes([.posixPermissions: NSNumber(value: envMode)], ofItemAtPath: env) }
                said.append(".env.local was put back as it was: the link had written a token line into it.")
            } else {
                try FileManager.default.removeItem(atPath: env)
                said.append(".env.local was removed again: the link had made it to hold a token line.")
            }
        }
        let ignore = Self.path(".gitignore", in: directory)
        if let data = FileManager.default.contents(atPath: ignore), let text = String(data: data, encoding: .utf8) {
            let was = before[".gitignore"].flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let cleaned = Self.without(".env*", in: text, unlessIn: was)
            if cleaned != text {
                try Data(cleaned.utf8).write(to: URL(fileURLWithPath: ignore), options: .atomic)
                said.append("The `.env*` line the link added to .gitignore was taken out again.")
            }
        }
        return said
    }

    /// `text` without the lines that are exactly `line`, when `was` had no such line: only what the link added goes.
    /// Lines are cut at the line feed alone, so a file with Windows line ends keeps them.
    static func without(_ line: String, in text: String, unlessIn was: String) -> String {
        func isLine(_ candidate: String) -> Bool { candidate.trimmingCharacters(in: CharacterSet(charactersIn: " \t\r")) == line }
        if was.components(separatedBy: "\n").contains(where: isLine) { return text }
        return text.components(separatedBy: "\n").filter { !isLine($0) }.joined(separator: "\n")
    }

    /// The watched files that are not as they were, relative to the folder.
    func changed() -> [String] {
        Self.watched.filter { FileManager.default.contents(atPath: Self.path($0, in: directory)) != before[$0] }
    }
}
