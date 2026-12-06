import Foundation

/// `login`: Vercel's CLI signed in on this Mac, in any phase.
///
/// - A token the host holds (`VERCEL_TOKEN`): every call runs on it, in its environment, and `whoami` reads it back.
///   One Vercel refuses is asked for again (a `token` interaction).
/// - Otherwise the CLI's own login is read back, and when nobody is signed in the CLI's sign-in (`vercel login`, an
///   OAuth device flow) is started on its own and answered at once: the page the person opens and the code it shows
///   (a `signin` interaction). A later `login`, or any call, reads it back.
/// - A sign-in that ends before the person could approve it asks for a token instead.
///
/// PIN: THE CALL NEVER WAITS ON THE PERSON (2026-12-06). The CLI waits for the approval, for minutes; the call waits
/// only for the page it gives, then answers. The sign-in runs in a session of its own (`Detaching`), its output kept in
/// the folder the host keeps for the agent (`LoginState`), so a host that ends the call's process leaves it running.
struct CLILogin: Sendable {
    let run: VercelRun
    let request: VercelRequest

    /// How long a sign-in the person has not finished is waited on before a new one is started: past the minutes the
    /// CLI's own device code lasts.
    static let window: Double = 900

    var folder: String { LoginState.folder(request.support) }

    func perform() async throws -> VercelOutcome {
        let cli = run.cli(directory: request.directory)
        let tool = try cli.tool()
        if cli.token != nil { return try await withToken(cli) }
        if let who = try await cli.signedIn() {
            settle()
            return signedIn(Who(who), via: "cli")
        }
        var ended: String?
        if let kept = LoginState.read(folder) {
            if kept.age(at: run.clock.now()) < Self.window, run.detacher.alive(kept.process) {
                return try await answer(kept, fresh: false, cli: cli)
            }
            ended = "The sign-in started at \(kept.started) ended without one (\(Self.last(LoginState.printed(folder)))): a new one is started."
            settle()
        }
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let process = try run.detacher.start(Command(label: "vercel login", executable: tool.executable,
                                                     arguments: tool.prefix + ["login", "--non-interactive", "--no-color"], directory: folder),
                                             log: LoginState.log(folder))
        let state = LoginState(process: process, started: ISO8601DateFormatter().string(from: run.clock.now()))
        state.write(to: folder)
        run.note("vercel: started Vercel's sign-in, waiting for the page it gives")
        var out = try await answer(state, fresh: true, cli: cli)
        if let ended { out.notes.insert(ended, at: 0) }
        return out
    }

    /// The sign-in under way, answered once it has given its page: waited for up to `run.loginWait` seconds.
    func answer(_ kept: LoginState, fresh: Bool, cli: VercelCLI) async throws -> VercelOutcome {
        var state = kept
        let deadline = run.clock.now().addingTimeInterval(run.loginWait)
        while state.url == nil {
            if let flow = DeviceFlow(LoginState.printed(folder)) {
                state.url = flow.url
                state.code = flow.code
                state.write(to: folder)
                break
            }
            if !run.detacher.alive(state.process) {
                // It left before giving a page: it signed in some other way, or it could not start.
                if let who = try await cli.signedIn() {
                    settle()
                    return signedIn(Who(who), via: "cli")
                }
                let printed = LoginState.printed(folder)
                settle()
                return try ended(printed, cli: cli)
            }
            if run.clock.now() >= deadline {
                var out = VercelOutcome(.login)
                out.facts.did = "starting"
                out.facts.login = LoginFact(state: "starting", via: "browser", started: state.started)
                out.notes.append("Vercel's sign-in is starting and has not given its page yet (the first run of npx downloads the CLI): call `login` again in a moment for the page the person opens.")
                return out
            }
            try await run.clock.sleep(0.25)
        }
        guard let url = state.url else { return VercelOutcome(.login) }
        var out = VercelOutcome(.login)
        out.facts.did = fresh ? "started" : "waiting"
        out.facts.login = LoginFact(state: "waiting", via: "browser", url: url, code: state.code, started: state.started)
        out.interactions = [.signin(url: url, code: state.code)]
        let page = "\(url)\(state.code.map { " (it shows the code \($0))" } ?? "")"
        out.notes.append(fresh
            ? "Vercel's sign-in is started: the person opens \(page) and approves it, and the CLI is signed in once they have. Then call again: `login`, or any call, reads it back."
            : "The sign-in started at \(state.started) is still waiting for the person: they open \(page) and approve it. Then call again.")
        out.notes.append("A token works instead: the person enters one into the host as the secret `\(VercelCLI.tokenName)` (made at \(VercelCLI.tokenPage)), never into the chat.")
        return out
    }

    /// Signed in with the token the host holds, or that token asked for again.
    func withToken(_ cli: VercelCLI) async throws -> VercelOutcome {
        if let who = try await cli.signedIn() { return signedIn(Who(who), via: "token") }
        var out = VercelOutcome(.login)
        out.expected = [VercelExpected(.login, "vercel")]
        out.facts.did = "asked"
        out.facts.login = LoginFact(state: "signed-out", via: "token")
        out.interactions = [.token]
        out.problems.append(VercelProblem("login", "Vercel refused the `\(VercelCLI.tokenName)` the host holds for this agent: it may have expired or been revoked. The person enters a new one (made at \(VercelCLI.tokenPage)); the next call runs on it."))
        return out
    }

    /// A sign-in that left before the person could approve it: the network is tried again; anything else asks for a token.
    func ended(_ printed: String, cli: VercelCLI) throws -> VercelOutcome {
        let result = CommandResult(status: 1, stderr: printed)
        let error = CLIFailure.error(result, label: "vercel login", tool: cli.typed)
        if case .reach = error, error != cli.signedOut { throw error }
        var out = VercelOutcome(.login)
        out.expected = [VercelExpected(.login, "vercel")]
        out.facts.did = "asked"
        out.facts.login = LoginFact(state: "signed-out", via: "browser")
        out.interactions = [.token]
        out.problems.append(VercelProblem("login", "`\(cli.typed) login` ended before the person could approve a sign-in: \(Self.last(printed)). A token works instead: the person enters one into the host as the secret `\(VercelCLI.tokenName)` (made at \(VercelCLI.tokenPage)), and the next call runs on it."))
        return out
    }

    func signedIn(_ who: Who, via: String) -> VercelOutcome {
        var out = VercelOutcome(.login)
        out.facts.user = who.user
        out.facts.team = who.team
        out.facts.teams = who.teams.map(\.slug)
        out.facts.did = "signed-in"
        out.facts.login = LoginFact(state: "signed-in", via: via)
        out.expected = [VercelExpected(.login, "vercel")]
        out.made = [VercelMade(.login, "vercel")]
        let teams = who.teams.isEmpty ? "" : ", in \(Router.list(who.teams.map(\.slug)))"
        out.notes.append(via == "token"
            ? "Signed in to Vercel as \(who.user)\(teams), with the token the host holds (`\(VercelCLI.tokenName)`): every call runs on it."
            : "Signed in to Vercel as \(who.user)\(teams), with the CLI's own login.")
        return out
    }

    /// A kept sign-in that is over: its process ended if it still runs, its files gone.
    func settle() {
        guard let kept = LoginState.read(folder) else { return }
        run.detacher.end(kept.process)
        LoginState.clear(folder)
    }

    /// A sentence about the sign-in still waiting for the person, for a call refused because nobody is signed in.
    func waiting() -> String? {
        guard let kept = LoginState.read(folder), kept.age(at: run.clock.now()) < Self.window, run.detacher.alive(kept.process) else { return nil }
        guard let url = kept.url ?? DeviceFlow(LoginState.printed(folder))?.url else {
            return "A sign-in started at \(kept.started) has not given its page yet: call `login` again in a moment."
        }
        return "A sign-in started at \(kept.started) is waiting for the person: they open \(url)\(kept.code.map { " (code \($0))" } ?? "") and approve it, then call again."
    }

    /// The CLI's last words, as a sentence.
    static func last(_ printed: String) -> String {
        let said = CLIFailure.said(CommandResult(status: 1, stderr: printed)).message
        return said == "it exited 1 and said nothing" ? "it said nothing" : said
    }
}
