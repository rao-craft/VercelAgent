import Foundation

/// `setup`: Vercel's CLI installed on this Mac with npm (`npm i -g vercel`), or updated when the one there is older than
/// the agent reads (`npm i -g vercel@latest`), then read back by `--version`. An act: it installs software, so it runs
/// only where a host's work may change things.
///
/// PIN: NODE.JS IS THE PERSON'S (2026-12-06). The CLI is an npm package; with no npm the call is refused as `device`,
/// naming `brew install node`. The agent installs Vercel's CLI and nothing else.
struct CLISetup: Sendable {
    let run: VercelRun

    /// The oldest CLI the agent reads: an older one is updated.
    static let oldest = 68
    /// How long an install may take: the CLI downloads a native binary of its own.
    static let installSeconds: Double = 900

    func perform() async throws -> VercelOutcome {
        var out = VercelOutcome(.setup)
        out.expected = [VercelExpected(.cli, "vercel")]
        var update = false
        if let path = run.finder.find("vercel") {
            let version = await version(of: path)
            if let major = version.flatMap(Self.major), major < Self.oldest {
                update = true
                out.notes.append("The Vercel CLI on this Mac (\(path)) is \(version ?? "old"), older than the \(Self.oldest) this agent reads: it is updated.")
            } else {
                out.facts.did = "present"
                out.facts.cli = CLIFact(tool: "vercel", version: version, path: path)
                if version == nil {
                    out.problems.append(VercelProblem("read-back", "`\(path) --version` said no version: run it to see what is there."))
                } else {
                    out.made = [VercelMade(.cli, "vercel")]
                }
                out.notes.append("Vercel's CLI is already on this Mac (\(path)\(version.map { ", \($0)" } ?? "")): nothing was installed. `login` signs it in.")
                return out
            }
        }
        guard let npm = run.finder.find("npm") else {
            throw VercelError.device("Node.js is not on this Mac, and Vercel's CLI is installed with its npm: install Node.js (`brew install node`), then call `setup` again.")
        }
        let line = update ? "npm i -g vercel@latest" : "npm i -g vercel"
        run.note("vercel: \(update ? "updating" : "installing") Vercel's CLI with `\(line)`")
        let result = await run.runner.run(Command(label: line, executable: npm, arguments: ["i", "-g", update ? "vercel@latest" : "vercel"],
                                                  seconds: Self.installSeconds))
        if result.timedOut {
            throw VercelError.reach("`\(line)` gave no answer in \(Int(Self.installSeconds)) seconds and was ended: npm's registry or the network is out of reach. Try again later.")
        }
        guard result.status == 0 else { throw Self.failure(result, line: line) }

        // Read back: the CLI on the PATH, else where npm put it.
        var path = run.finder.find("vercel")
        let onPath = path != nil
        if path == nil, let prefix = await prefix(npm) {
            let candidate = (prefix as NSString).appendingPathComponent("bin/vercel")
            if run.finder.isExecutable(candidate) { path = candidate }
        }
        guard let path else {
            out.problems.append(VercelProblem("read-back", "`\(line)` finished, and no `vercel` is on the PATH or in npm's own folder: run `\(line)` in a terminal to see what it says."))
            return out
        }
        let version = await version(of: path)
        out.facts.cli = CLIFact(tool: onPath || run.finder.find("npx") == nil ? "vercel" : "npx --yes vercel@latest", version: version, path: path)
        if let version, (Self.major(version) ?? Self.oldest) >= Self.oldest {
            out.made = [VercelMade(.cli, "vercel")]
            out.facts.did = update ? "updated" : "installed"
            out.notes.append("Vercel's CLI \(version) is \(update ? "updated" : "installed") at \(path), with `\(line)`. `login` signs it in.")
        } else {
            out.problems.append(VercelProblem("read-back", "`\(line)` finished, and `\(path) --version` says \(version ?? "no version"): run `\(line)` in a terminal to see what it says."))
        }
        if !onPath {
            out.problems.append(VercelProblem("path", "Vercel's CLI is at \(path), a folder not on the PATH this agent was started with: its calls run it through npx until the PATH holds that folder."))
        }
        return out
    }

    /// What `--version` says, as `68.6.0`; nil when it says none.
    func version(of path: String) async -> String? {
        let result = await run.runner.run(Command(label: "vercel --version", executable: path, arguments: ["--version"], seconds: 60))
        guard result.status == 0 else { return nil }
        let said = result.stdout + "\n" + result.stderr
        return said.range(of: #"\d+\.\d+\.\d+"#, options: .regularExpression).map { String(said[$0]) }
    }

    /// npm's global folder, whose `bin` holds what `npm i -g` installs.
    func prefix(_ npm: String) async -> String? {
        let result = await run.runner.run(Command(label: "npm prefix -g", executable: npm, arguments: ["prefix", "-g"], seconds: 30))
        let prefix = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return result.status == 0 && !prefix.isEmpty ? prefix : nil
    }

    static func major(_ version: String) -> Int? { version.split(separator: ".").first.flatMap { Int($0) } }

    /// What npm refused, by whose it is to fix: a folder it may not write is the person's, the registry out of reach is
    /// tried again.
    static func failure(_ result: CommandResult, line: String) -> VercelError {
        let text = result.stderr + "\n" + result.stdout
        let lines = text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let npm = lines.compactMap { line -> String? in
            for prefix in ["npm error ", "npm ERR! "] where line.hasPrefix(prefix) { return String(line.dropFirst(prefix.count)) }
            return nil
        }
        let message = npm.first { $0.contains("Error:") } ?? npm.first ?? CLIFailure.said(result).message
        let lower = text.lowercased()
        if lower.contains("eacces") || lower.contains("permission denied") || lower.contains("eperm") {
            return .device("`\(line)` could not write npm's global folder (\(message)): give npm a folder of the person's own (`npm config set prefix ~/.npm-global`, with its `bin` on the PATH), or install Node.js with Homebrew, then call `setup` again.")
        }
        if lower.range(of: #"enotfound|econnre|etimedout|eai_again|network|fetch failed|socket hang up|e404|e5\d\d"#, options: .regularExpression) != nil {
            return .reach("npm's registry could not be reached for `\(line)`: \(message). Check the network and try again in a minute.")
        }
        return .device("`\(line)` failed: \(message). Run it in a terminal to see the whole of what npm says.")
    }
}
