import Foundation

/// A `vercel` that answers from the recordings, as a real file on a PATH: the agent finds it by its name, starts it as
/// a process and reads its pipes, exactly as it does the real CLI. Nothing in the agent knows it is not.
enum RecordedCLI {
    static let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures/vercel", isDirectory: true)

    struct File: Decodable {
        var command: String
        var status: Int32
        var stdout: String
        var stderr: String
    }

    static func file(_ name: String) throws -> File {
        try JSONDecoder().decode(File.self, from: Data(contentsOf: fixtures.appendingPathComponent(name + ".json")))
    }

    /// Writes `vercel` into a new folder and answers the folder: put it first on a PATH. Each recording answers the
    /// command it was recorded from, whatever team the call is scoped to.
    static func install(_ names: [String]) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vercel-recorded-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var script = """
            #!/bin/sh
            # A recorded vercel, for tests: it answers a command with what was recorded for it and reaches nothing.
            words=""
            skip=0
            for word in "$@"; do
              if [ "$skip" = 1 ]; then skip=0; continue; fi
              case "$word" in --non-interactive|--no-color) continue ;; --scope) skip=1; continue ;; esac
              words="$words $word"
            done
            case "vercel$words" in

            """
        for name in names {
            let file = try file(name)
            script += "  \"\(file.command)\")\n"
            if !file.stdout.isEmpty { script += "cat <<'RECORDED_OUT'\n\(file.stdout.hasSuffix("\n") ? file.stdout : file.stdout + "\n")RECORDED_OUT\n" }
            if !file.stderr.isEmpty { script += "cat >&2 <<'RECORDED_ERR'\n\(file.stderr.hasSuffix("\n") ? file.stderr : file.stderr + "\n")RECORDED_ERR\n" }
            script += "exit \(file.status) ;;\n"
        }
        script += "  *) echo \"Error: no recorded answer for vercel$words\" >&2; exit 1 ;;\nesac\n"
        let tool = folder.appendingPathComponent("vercel")
        try Data(script.utf8).write(to: tool)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        return folder
    }
}

final class Lines: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    var all: [String] { lock.withLock { lines } }
    var say: @Sendable (String) -> Void { { [weak self] line in self?.lock.withLock { self?.lines.append(line) } } }
}
