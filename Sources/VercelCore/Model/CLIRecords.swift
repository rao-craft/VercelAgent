import Foundation

// What Vercel's CLI prints, as this package reads it: only the keys it uses, each optional where the CLI may leave it
// out, so a field the CLI adds or drops never fails a read. The shapes are the CLI's own (68.x): `whoami --json`,
// `list --json`, `inspect --json`, `env ls --json`, `env add --json`, `env rm --json`, `redeploy --json`,
// `link --json`, `deploy --json`, `promote --json`, `logs --json`, and the REST records `vercel api` passes through.

/// A value the CLI writes as a string, a number or a boolean, read as its words.
struct Loose: Decodable, Sendable, Equatable {
    var text: String?

    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if let string = try? value.decode(String.self) { text = string }
        else if let number = try? value.decode(Int.self) { text = String(number) }
        else if let number = try? value.decode(Double.self) { text = String(number) }
        else if let flag = try? value.decode(Bool.self) { text = String(flag) }
        else { text = nil }
    }
}

/// One string or a list of them (`target` is written both ways).
struct OneOrMany: Decodable, Sendable, Equatable {
    var values: [String]

    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if let many = try? value.decode([String].self) { values = many }
        else if let one = try? value.decode(String.self) { values = [one] }
        else { values = [] }
    }
}

struct WhoRecord: Decodable, Sendable {
    struct Team: Decodable, Sendable { var id: String?; var slug: String?; var name: String? }
    var loggedIn: Bool?
    var username: String?
    var email: String?
    var team: Team?
    var teams: [Team]?
}

struct DeploymentRow: Decodable, Sendable {
    var id: String?
    var uid: String?
    var url: String?
    var name: String?
    var state: String?
    var readyState: String?
    var target: String?
    var createdAt: Double?
    var created: Double?
    var meta: [String: Loose]?
    var alias: [String]?
    var projectId: String?
}

struct DeploymentList: Decodable, Sendable { var deployments: [DeploymentRow] }

struct InspectRecord: Decodable, Sendable {
    struct Build: Decodable, Sendable {
        struct Output: Decodable, Sendable {
            struct Lambda: Decodable, Sendable { var deployedTo: [String]? }
            var type: String?
            var path: String?
            var size: Double?
            var lambda: Lambda?
        }
        var entrypoint: String?
        var readyState: String?
        var output: [Output]?
    }
    var id: String
    var name: String?
    var url: String?
    var target: String?
    var readyState: String?
    var readyStateReason: String?
    var createdAt: Double?
    var aliases: [String]?
    var builds: [Build]?
    var contextName: String?
}

struct LogEvent: Decodable, Sendable {
    var created: Double?
    var text: String?
    var level: String?
    var type: String?
}

struct RuntimeLine: Decodable, Sendable {
    struct Record: Decodable, Sendable {
        var timestamp: Loose?
        var level: String?
        var message: String?
        var requestPath: String?
        var requestMethod: String?
        var statusCode: Loose?
        var httpStatus: Loose?
    }
    var type: String?
    var data: Record?
}

/// PIN: no `value`. `env ls --json` carries the readable value of a Config variable; this type has no place for it, so
/// it is dropped as the output is read and cannot reach an answer, a note or an error.
struct EnvRow: Decodable, Sendable {
    var key: String
    var type: String?
    var visibility: String?
    var target: OneOrMany?
    var gitBranch: String?
}

struct EnvList: Decodable, Sendable { var envs: [EnvRow] }

struct EnvChanged: Decodable, Sendable {
    var env: EnvRow?
    var outcome: String?
    var replaced: Bool?
}

struct ShortDeployment: Decodable, Sendable {
    var id: String?
    var url: String?
    var name: String?
    var projectId: String?
    var target: String?
    var readyState: String?
    var inspectorUrl: String?
    var productionUrl: String?
}

struct DeploymentChanged: Decodable, Sendable {
    var deployment: ShortDeployment?
    var outcome: String?
    var status: String?
    var message: String?
}

struct LinkRecord: Decodable, Sendable {
    struct Link: Decodable, Sendable { var teamId: String?; var projectId: String?; var projectName: String? }
    var link: Link?
    var outcome: String?
    var projectCreated: Bool?
}

struct ProjectRecord: Decodable, Sendable {
    struct GitLink: Decodable, Sendable { var type: String?; var org: String?; var repo: String?; var productionBranch: String? }
    struct Targets: Decodable, Sendable {
        struct Production: Decodable, Sendable { var id: String?; var alias: [String]?; var url: String? }
        var production: Production?
    }
    var id: String
    var name: String
    var accountId: String?
    var framework: String?
    var link: GitLink?
    var targets: Targets?
}

struct ProjectList: Decodable, Sendable { var projects: [ProjectRecord] }

struct DomainRecord: Decodable, Sendable {
    struct Project: Decodable, Sendable { var name: String? }
    var projects: [Project]?
}

/// What the CLI says when it refuses, in non-interactive mode: `{"status": "error", "reason", "message", "hint", "next"}`.
struct ErrorDocument: Decodable, Sendable {
    struct Next: Decodable, Sendable { var command: String? }
    var status: String?
    var reason: String?
    var message: String?
    var hint: String?
    var next: [Next]?
}

enum CLIText {
    /// The JSON a command printed: the whole of its output, or what starts at its first line that opens an object or a
    /// list (a CLI may say a line before it).
    static func decode<T: Decodable>(_ type: T.Type, from text: String) -> T? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let value = try? JSONDecoder().decode(T.self, from: Data(trimmed.utf8)) { return value }
        let lines = trimmed.components(separatedBy: "\n")
        guard let start = lines.firstIndex(where: { $0.hasPrefix("{") || $0.hasPrefix("[") }), start > 0 else { return nil }
        return try? JSONDecoder().decode(T.self, from: Data(lines[start...].joined(separator: "\n").utf8))
    }

    /// An address as it is asked: the CLI writes a deployment's as a bare host, and `deploy` with its scheme.
    static func address(_ said: String) -> String { said.contains("://") ? said : "https://" + said }
}
