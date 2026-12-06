import Darwin
import XCTest
@testable import VercelCore

/// The sign-in and the install on real processes: the stand-in CLI and npm in `Tests/Fixtures/standin`, which reach
/// nothing and sign nobody in. The sign-in starts in a session of its own, prints its page and waits; the call answers
/// the page at once; the stand-in is "approved" by a file, and a later call reads it back.
final class DetachedLoginTests: XCTestCase {
    static let standin = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures/standin", isDirectory: true)

    var root: URL!
    var state: URL { root.appendingPathComponent("state") }
    var support: URL { root.appendingPathComponent("support") }

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("vercel-signin-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: state, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("site"), withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        // A stand-in sign-in still waiting is ended with the test.
        if let kept = LoginState.read(support.path), kept.process.pid > 0 { kill(-kept.process.pid, SIGKILL) }
        try? FileManager.default.removeItem(at: root)
    }

    func standin(path: String? = nil, more: [String: String] = [:], token: String? = nil) -> VercelRun {
        var environment = ["PATH": path ?? Self.standin.path + ":/usr/bin:/bin", "STANDIN_STATE": state.path, "HOME": root.path]
        environment.merge(more) { _, new in new }
        var run = VercelRun(runner: ProcessRunner(environment: environment), http: URLSessionChecker(), finder: ToolFinder(environment: environment),
                            environment: environment, token: HeldSecret(VercelCLI.tokenName, token))
        run.loginWait = 20
        return run
    }

    func request(_ action: VercelAction, moment: VercelMoment? = .sourcing) -> VercelRequest {
        VercelRequest(action: action, directory: root.appendingPathComponent("site").path, moment: moment, support: support.path)
    }

    func testTheSignInStartsOnItsOwnAnswersItsPageAtOnceAndIsReadBackOnceApproved() async throws {
        let run = standin()
        let began = Date()
        let outcome = try await run.run(request(.login))
        XCTAssertLessThan(Date().timeIntervalSince(began), 10, "answered once the page was printed, not once the person approved")
        XCTAssertEqual(outcome.interactions, [.signin(url: "https://vercel.com/oauth/device?user_code=WDJB-MJHT", code: "WDJB-MJHT")])
        XCTAssertEqual(outcome.facts.did, "started")

        let kept = try XCTUnwrap(LoginState.read(support.path))
        let pid = kept.process.pid
        XCTAssertEqual(kill(pid, 0), 0, "the sign-in still waits for the person after the call answered")
        XCTAssertEqual(getsid(pid), pid, "in a session of its own, so a host that ends the call's process group leaves it running")
        XCTAssertNotEqual(getpgid(pid), getpgrp())
        XCTAssertTrue(ProcessDetacher().alive(kept.process))
        XCTAssertFalse(ProcessDetacher().alive(DetachedProcess(pid: pid, started: (kept.process.started ?? 0) - 10)), "another process by the same id is not it")

        let again = try await run.run(request(.login))
        XCTAssertEqual(again.facts.did, "waiting", "a second call answers the same sign-in")

        // The person approves; the stand-in signs in and leaves.
        FileManager.default.createFile(atPath: state.appendingPathComponent("approved").path, contents: Data())
        let gone = Date().addingTimeInterval(10)
        while ProcessDetacher().alive(kept.process), Date() < gone { try await Task.sleep(nanoseconds: 100_000_000) }
        XCTAssertFalse(ProcessDetacher().alive(kept.process))

        let back = try await run.run(request(.login))
        XCTAssertEqual(back.facts.did, "signed-in")
        XCTAssertEqual(back.facts.user, "mara")
        XCTAssertEqual(back.facts.login, LoginFact(state: "signed-in", via: "cli"))
        XCTAssertNil(LoginState.read(support.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: LoginState.log(support.path)))
        let argv = try String(contentsOf: state.appendingPathComponent("argv.log"), encoding: .utf8)
        XCTAssertEqual(argv.components(separatedBy: "\n").filter { $0 == "vercel login" }.count, 1, "one sign-in started in all: \(argv)")
    }

    func testASignInThatCannotStartAsksForAToken() async throws {
        let outcome = try await standin(more: ["STANDIN_LOGIN": "refuse"]).run(request(.login))
        XCTAssertEqual(outcome.interactions, [.token])
        XCTAssertTrue(outcome.problems.first?.text.contains("`vercel login` needs a person") == true, "\(outcome.problems)")
        XCTAssertNil(LoginState.read(support.path))
    }

    func testATokenRidesTheCLIsEnvironmentAndNeverItsWords() async throws {
        let token = "made-up-token-0000-standin"
        try Data(token.utf8).write(to: state.appendingPathComponent("token"))
        let run = standin(more: ["STANDIN_ECHO": "1"], token: token)
        let outcome = try await run.run(request(.login))
        XCTAssertEqual(outcome.facts.login, LoginFact(state: "signed-in", via: "token"))
        XCTAssertEqual(outcome.facts.user, "mara", "the stand-in read the token from its environment")
        do {
            _ = try await run.run(request(.usage, moment: nil))
            XCTFail("the stand-in answers no usage")
        } catch let error as VercelError {
            XCTAssertTrue(error.description.contains("[secret VERCEL_TOKEN]"), "the stand-in said it back, and it was withheld: \(error)")
            XCTAssertFalse(error.description.contains(token), "\(error)")
        }
        let argv = try String(contentsOf: state.appendingPathComponent("argv.log"), encoding: .utf8)
        XCTAssertFalse(argv.contains(token), "never on a command line: \(argv)")
        XCTAssertTrue(argv.contains("vercel whoami --json"))
    }

    func testSetupInstallsTheCLIWithNpmAndReadsItBack() async throws {
        let npm = root.appendingPathComponent("npm-bin"), bin = root.appendingPathComponent("npm/bin")
        try FileManager.default.createDirectory(at: npm, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: Self.standin.appendingPathComponent("npm"), to: npm.appendingPathComponent("npm"))
        let run = standin(path: "\(npm.path):\(bin.path):/usr/bin:/bin",
                      more: ["STANDIN_BIN": bin.path, "STANDIN_SOURCE": Self.standin.appendingPathComponent("vercel").path])
        let outcome = try await run.run(request(.setup, moment: .craft))
        XCTAssertEqual(outcome.facts.did, "installed")
        XCTAssertEqual(outcome.facts.cli, CLIFact(tool: "vercel", version: "68.6.0", path: bin.appendingPathComponent("vercel").path))
        XCTAssertEqual(outcome.made, [VercelMade(.cli, "vercel")])
        XCTAssertEqual(outcome.problems, [])

        let again = try await run.run(request(.setup, moment: .test))
        XCTAssertEqual(again.facts.did, "present", "a second setup installs nothing")
    }
}
