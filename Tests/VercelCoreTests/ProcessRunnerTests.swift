import XCTest
@testable import VercelCore

/// The one door a real process goes through: what it is handed, what comes back, and that it never holds a call.
final class ProcessRunnerTests: XCTestCase {
    let runner = ProcessRunner(environment: ["PATH": "/usr/bin:/bin", "TIDEWATER": "harbor"])

    func shell(_ script: String, input: String? = nil, seconds: Double = 10) -> Command {
        Command(label: "sh", executable: "/bin/sh", arguments: ["-c", script], directory: NSTemporaryDirectory(), input: input, seconds: seconds)
    }

    func testItAnswersWithStatusAndBothStreams() async {
        let result = await runner.run(shell("echo out; echo err >&2; exit 3"))
        XCTAssertEqual(result, CommandResult(status: 3, stdout: "out\n", stderr: "err\n"))
    }

    func testItRunsInTheEnvironmentItWasGivenAndNoOther() async {
        let result = await runner.run(shell("echo \"$TIDEWATER:${HOME:-none}\""))
        XCTAssertEqual(result.stdout, "harbor:none\n")
    }

    func testStandardInputIsClosedUnlessTheCommandCarriesSome() async {
        let closed = await runner.run(shell("cat; echo done"))
        XCTAssertEqual(closed.stdout, "done\n", "a read ends at once: nothing can wait on a prompt")
        let fed = await runner.run(shell("cat", input: "tide-secret-value-7f3a9c"))
        XCTAssertEqual(fed.stdout, "tide-secret-value-7f3a9c", "written once, then closed")
    }

    func testAProcessThatLeavesWithoutReadingDoesNotTakeTheCallerDown() async {
        let result = await runner.run(shell("exit 2", input: String(repeating: "x", count: 200_000)))
        XCTAssertEqual(result.status, 2)
    }

    func testAProcessThatGivesNoAnswerIsEndedAtItsLimit() async {
        let started = Date()
        let result = await runner.run(shell("echo before; sleep 30", seconds: 0.5))
        XCTAssertTrue(result.timedOut)
        XCTAssertEqual(result.status, 124)
        XCTAssertEqual(result.stdout, "before\n", "what it said before is kept")
        XCTAssertLessThan(Date().timeIntervalSince(started), 8)
    }

    func testMoreThanAPipeHoldsIsReadWhole() async {
        let result = await runner.run(shell("head -c 300000 /dev/zero | tr '\\0' 'a'"))
        XCTAssertEqual(result.stdout.count, 300_000)
    }

    func testAToolThatIsNotThereIsStatus127() async {
        let result = await runner.run(Command(label: "vercel whoami", executable: "/made/up/bin/vercel", arguments: ["whoami"]))
        XCTAssertEqual(result.status, 127)
        XCTAssertTrue(result.stderr.contains("could not be started"), result.stderr)
    }

    func testAToolIsFoundByItsNameOnThePath() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vercel-finder-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let tool = folder.appendingPathComponent("vercel")
        try Data("#!/bin/sh\necho 68.6.0\n".utf8).write(to: tool)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        let finder = ToolFinder(environment: ["PATH": "/made/up/bin::\(folder.path):/usr/bin"])
        XCTAssertEqual(finder.find("vercel"), tool.path)
        XCTAssertEqual(finder.find("env"), "/usr/bin/env")
        XCTAssertNil(finder.find("no-such-tool-7f3a"))
        XCTAssertNil(ToolFinder(environment: [:]).find("vercel"), "no PATH, no tool: never a path written in the agent")
    }
}
