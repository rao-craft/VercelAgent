import Foundation

/// Where a variable's value is read from, so it never rides a call: a file, or an environment variable by its NAME.
/// The value goes from here to the CLI's standard input and nowhere else.
public enum ValueSource {
    /// `from` is a file when one is there (relative to the host's folder, `~` understood): its `NAME=` line when it is
    /// written as an env file, else its whole text. Otherwise it is the name of a variable in the agent's environment.
    public static func read(_ from: String, name: String, directory: String?, environment: [String: String]) throws -> String {
        let expanded = (from as NSString).expandingTildeInPath
        let path = expanded.hasPrefix("/") || directory == nil ? expanded : (directory! as NSString).appendingPathComponent(expanded)
        var isFolder: ObjCBool = false
        if FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), !isFolder.boolValue {
            guard let data = FileManager.default.contents(atPath: path), data.count <= 65_536, let text = String(data: data, encoding: .utf8) else {
                throw VercelError.call("`from` names \(from), which is not a text file under 64 KB: give a file whose text (or whose `\(name)=` line) is the value.")
            }
            let value = try self.value(in: text, name: name, file: from)
            guard !value.isEmpty else { throw VercelError.call("\(from) holds no value for \(name): write it there, then call again.") }
            return value
        }
        if let value = environment[from], !value.isEmpty { return value }
        throw VercelError.call("`from` is `\(from)`, which is neither a file here nor a variable set in the agent's environment: give a file's path (its `\(name)=` line, or its whole text, is the value) or an environment variable's name.")
    }

    static func value(in text: String, name: String, file: String) throws -> String {
        let assignment = #"^\s*(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=(.*)$"#
        var written = false
        for line in text.components(separatedBy: .newlines) {
            guard let match = line.range(of: assignment, options: .regularExpression), match.lowerBound == line.startIndex,
                  let equals = line.firstIndex(of: "=") else { continue }
            written = true
            let key = line[..<equals].replacingOccurrences(of: "export", with: "").trimmingCharacters(in: .whitespaces)
            guard key == name else { continue }
            var value = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            for quote in ["\"", "'"] where value.count >= 2 && value.hasPrefix(quote) && value.hasSuffix(quote) { value = String(value.dropFirst().dropLast()) }
            return value
        }
        if written { throw VercelError.call("\(file) is written as an env file and has no `\(name)=` line: add the line, or give a file whose whole text is the value.") }
        var whole = text
        if whole.hasSuffix("\n") { whole.removeLast() }
        if whole.hasSuffix("\r") { whole.removeLast() }
        return whole
    }
}

/// Takes a value out of anything about to be said: an answer, a note, a refusal.
public struct Redactor: Sendable {
    public var secrets: [String]
    /// What is said in a value's place.
    public var said: String

    public init(_ secrets: [String] = [], as said: String = "‹value›") {
        self.secrets = secrets.filter { $0.count >= 4 }
        self.said = said
    }

    public func clean(_ text: String) -> String {
        secrets.reduce(text) { $0.replacingOccurrences(of: $1, with: said) }
    }
}
