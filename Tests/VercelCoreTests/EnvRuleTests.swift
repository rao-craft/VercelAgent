import XCTest
@testable import VercelCore

/// The type a variable's name needs, where its value is read from, and that it is taken out of whatever is said.
final class EnvRuleTests: XCTestCase {
    func testAPublicNameIsNeverASecret() {
        for name in ["NEXT_PUBLIC_API_URL", "VITE_API", "PUBLIC_SITE", "NUXT_PUBLIC_KEY", "REACT_APP_NAME", "EXPO_PUBLIC_X", "GATSBY_ID"] {
            for target in EnvRule.targets {
                XCTAssertEqual(EnvRule.type(for: name, target: target), .config, "\(name) in \(target)")
            }
        }
        XCTAssertEqual(EnvRule.publicPrefix(of: "NEXT_PUBLIC_API_URL"), "NEXT_PUBLIC_")
        XCTAssertNil(EnvRule.publicPrefix(of: "API_URL_NEXT_PUBLIC_"), "a prefix, not a part")
    }

    func testEverythingElseIsASecretExceptInDevelopment() {
        XCTAssertEqual(EnvRule.type(for: "API_TOKEN", target: "production"), .secret)
        XCTAssertEqual(EnvRule.type(for: "DATABASE_URL", target: "preview"), .secret)
        XCTAssertEqual(EnvRule.type(for: "API_TOKEN", target: "development"), .config, "Vercel keeps no secret in development")
    }

    func testTargetsAreGroupedByTheTypeEachNeeds() {
        let mixed = EnvRule.plan(name: "API_TOKEN", targets: ["production", "preview", "development"])
        XCTAssertEqual(mixed.map(\.type), [.secret, .config])
        XCTAssertEqual(mixed.map(\.targets), [["production", "preview"], ["development"]])
        let open = EnvRule.plan(name: "NEXT_PUBLIC_API_URL", targets: ["production", "preview", "development"])
        XCTAssertEqual(open.map(\.type), [.config])
        XCTAssertEqual(open.map(\.targets), [["production", "preview", "development"]])
    }

    func testANameIsLettersDigitsAndUnderscores() {
        XCTAssertTrue(EnvRule.isName("NEXT_PUBLIC_API_URL"))
        XCTAssertTrue(EnvRule.isName("_private2"))
        XCTAssertFalse(EnvRule.isName("2FAST"))
        XCTAssertFalse(EnvRule.isName("API-TOKEN"))
        XCTAssertFalse(EnvRule.isName("API_TOKEN=value"), "a value written into the name is refused as a name")
    }

    // MARK: Where the value is read from

    func folder() -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vercel-env-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder
    }

    func testAnEnvFileGivesItsLineForTheName() throws {
        let folder = folder()
        try Data("# local\nAPI_TOKEN=other-value\nexport NEXT_PUBLIC_API_URL=\"https://api.tidewater.example\"\nEMPTY=\n".utf8).write(to: folder.appendingPathComponent(".env.local"))
        XCTAssertEqual(try ValueSource.read(".env.local", name: "NEXT_PUBLIC_API_URL", directory: folder.path, environment: [:]), "https://api.tidewater.example")
        XCTAssertEqual(try ValueSource.read(".env.local", name: "API_TOKEN", directory: folder.path, environment: [:]), "other-value")
        XCTAssertThrowsError(try ValueSource.read(".env.local", name: "MISSING", directory: folder.path, environment: [:])) { error in
            XCTAssertTrue("\(error)".contains("no `MISSING=` line"), "\(error)")
            XCTAssertFalse("\(error)".contains("other-value"), "a refusal says no value")
        }
        XCTAssertThrowsError(try ValueSource.read(".env.local", name: "EMPTY", directory: folder.path, environment: [:])) { error in
            XCTAssertTrue("\(error)".contains("holds no value for EMPTY"), "\(error)")
        }
    }

    func testAFileThatIsNotAnEnvFileIsTheValueWhole() throws {
        let folder = folder()
        try Data("tide-secret-value-7f3a9c\n".utf8).write(to: folder.appendingPathComponent("token.txt"))
        XCTAssertEqual(try ValueSource.read("token.txt", name: "API_TOKEN", directory: folder.path, environment: [:]), "tide-secret-value-7f3a9c", "one trailing newline is not the value's")
        XCTAssertEqual(try ValueSource.read(folder.appendingPathComponent("token.txt").path, name: "API_TOKEN", directory: nil, environment: [:]), "tide-secret-value-7f3a9c")
    }

    func testAnEnvironmentVariableIsReadByItsName() throws {
        XCTAssertEqual(try ValueSource.read("TIDEWATER_TOKEN", name: "API_TOKEN", directory: folder().path, environment: ["TIDEWATER_TOKEN": "tide-secret-value-7f3a9c"]), "tide-secret-value-7f3a9c")
    }

    func testNeitherAFileNorAVariableIsACallRefusalThatSaysBothWays() {
        XCTAssertThrowsError(try ValueSource.read("nowhere", name: "API_TOKEN", directory: folder().path, environment: [:])) { error in
            guard case .call(let reasons)? = error as? VercelError else { return XCTFail("\(error)") }
            XCTAssertTrue(reasons[0].contains("neither a file here nor a variable set"), reasons[0])
        }
    }

    func testAValueIsTakenOutOfAnythingSaid() {
        let redactor = Redactor(["tide-secret-value-7f3a9c"])
        XCTAssertEqual(redactor.clean("Invalid value \"tide-secret-value-7f3a9c\" given"), "Invalid value \"‹value›\" given")
        XCTAssertEqual(redactor.clean(VercelError.call("no: tide-secret-value-7f3a9c")), .call("no: ‹value›"))
        XCTAssertEqual(Redactor(["on"]).clean("production"), "production", "a value too short to be told from a word is not hunted through the answer")
    }
}
