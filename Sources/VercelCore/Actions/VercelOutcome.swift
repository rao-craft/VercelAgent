import Foundation

/// One deployment, as an answer says it.
public struct DeploymentFact: Codable, Sendable, Equatable {
    public var id: String
    public var url: String?
    /// `QUEUED`, `INITIALIZING`, `BUILDING`, `READY`, `ERROR` or `CANCELED`, as Vercel says it.
    public var state: String
    /// `production` or `preview`.
    public var target: String?
    public var commit: String?
    public var branch: String?
    public var created: String?
    /// Why it failed, in Vercel's words.
    public var reason: String?
    /// The addresses that point at it.
    public var aliases: [String]?
}

/// What a health route answered.
public struct HealthFact: Codable, Sendable, Equatable {
    public var path: String
    public var status: Int?
    /// The first of its words.
    public var says: String?
    public var error: String?
    /// After `env-set`: whether its words hold the variable's name.
    public var named: Bool?
}

/// An address asked from outside, as a visitor would.
public struct LiveFact: Codable, Sendable, Equatable {
    public var address: String
    public var status: Int?
    public var error: String?
    public var health: HealthFact?
}

/// PIN: a variable by its name, its type and its targets. There is no place here for a value.
public struct EnvFact: Codable, Sendable, Equatable {
    public var name: String
    /// `secret` (never readable again) or `config`.
    public var type: String
    public var targets: [String]
    public var branch: String?
}

public struct ProjectFact: Codable, Sendable, Equatable {
    public var name: String
    public var team: String?
    /// The repository a push deploys from, `owner/name`.
    public var repository: String?
    public var productionBranch: String?
    public var framework: String?
    public var live: String?
}

public struct FunctionFact: Codable, Sendable, Equatable {
    public var path: String
    public var bytes: Int
    public var regions: [String]?
}

/// One project's deployments counted, and the functions of what it serves now.
public struct UsageFact: Codable, Sendable, Equatable {
    public var project: String
    /// How many of its latest deployments were read.
    public var deployments: Int
    public var ready: Int
    public var failed: Int
    public var production: Int
    public var functions: Int
    public var functionBytes: Int
    public var largest: FunctionFact?
}

/// Whether a domain or a folder is on Vercel, and how that is known.
public struct HostingFact: Codable, Sendable, Equatable {
    public var subject: String
    public var onVercel: Bool
    public var team: String?
    public var project: String?
    /// The `Server` an outside request named.
    public var server: String?
    public var why: String
}

/// The agent's own keys of an answer: only what the action found is said, so an answer is as long as its facts.
public struct VercelFacts: Codable, Sendable, Equatable {
    public var action: String
    /// What an acting call did, in a word: `linked`, `added`, `replaced`, `removed`, `redeployed`, `retriggered`,
    /// `deployed`, `promoted`, `rolled-back`, `aliased`; `installed`, `updated`, `present` (setup); `signed-in`,
    /// `started`, `waiting`, `starting`, `asked` (login).
    public var did: String?
    public var user: String?
    public var team: String?
    public var teams: [String]?
    public var project: String?
    /// Why the call went to this team and project.
    public var route: String?
    public var linked: Bool?
    public var repository: String?
    public var productionBranch: String?
    /// Whether a push to the repository makes a deployment.
    public var pushDeploys: Bool?
    public var branch: String?
    public var commit: String?
    public var pushed: Bool?
    public var deployment: DeploymentFact?
    public var deployments: [DeploymentFact]?
    public var live: LiveFact?
    public var envs: [EnvFact]?
    public var projects: [ProjectFact]?
    public var functions: [FunctionFact]?
    public var usage: [UsageFact]?
    public var hosting: HostingFact?
    public var log: [String]?
    /// The actions that run only when the person's own request says so.
    public var needsWord: [String]?
    /// The seconds a watch took.
    public var waited: Int?
    /// This Mac's CLI, as `setup` found or left it.
    public var cli: CLIFact?
    /// The CLI's login, as `login` found or left it.
    public var login: LoginFact?

    public init(action: String) { self.action = action }

    /// Its keys, in the order it writes and reads them: what each action is declared to give is said in these
    /// (`VercelAction.gives`).
    public enum CodingKeys: String, CodingKey, CaseIterable, Sendable {
        case action, did, user, team, teams, project, route, linked, repository, productionBranch, pushDeploys, branch, commit, pushed
        case deployment, deployments, live, envs, projects, functions, usage, hosting, log, needsWord, waited, cli, login
    }
}

/// One thing an acting call made and read back, as the answer standard counts it.
public struct VercelMade: Sendable, Equatable {
    /// PIN: A SIGN-IN IS NOT A THING MADE (2026-12-06). `login` runs in every phase, so it is declared as a look, and a
    /// look makes nothing: its answer says what it did in `did` and `login`, never in `made` or `expected`.
    public enum Kind: String, Sendable, CaseIterable { case link, deployment, env, commit, alias, cli }
    /// A file the call wrote into the folder is `written` or `rewritten`; `removed` is a thing taken away. A thing
    /// made on Vercel has no file: it is `remote`, which the agent says in the standard's words (`VercelResult`).
    public enum State: String, Sendable { case written, rewritten, unchanged, removed, remote }

    public var kind: Kind
    public var name: String
    public var path: String?
    public var state: State

    public init(_ kind: Kind, _ name: String, path: String? = nil, state: State = .remote) {
        self.kind = kind; self.name = name; self.path = path; self.state = state
    }
}

public struct VercelExpected: Sendable, Equatable {
    public var kind: VercelMade.Kind
    public var name: String
    public init(_ kind: VercelMade.Kind, _ name: String) { self.kind = kind; self.name = name }
}

public struct VercelProblem: Sendable, Equatable {
    /// One lowercase word: `not-pushed`, `no-deployment`, `timeout`, `failed`, `canceled`, `live`, `health`, `target`,
    /// `read-back`, `logs`, `path`, `login`.
    public var kind: String
    public var text: String
    public init(_ kind: String, _ text: String) { self.kind = kind; self.text = text }
}

/// What a call answers: its facts, what to know in a sentence each, for an acting call what it was asked for, what it
/// made (each read back) and what it could only do in part, and what it asks the person to do.
public struct VercelOutcome: Sendable, Equatable {
    public var facts: VercelFacts
    public var notes: [String] = []
    public var made: [VercelMade] = []
    public var expected: [VercelExpected] = []
    public var problems: [VercelProblem] = []
    /// The files the call wrote in the host's folder, relative to it.
    public var paths: [String] = []
    /// What the person is asked to do: a sign-in to approve, a token to enter.
    public var interactions: [VercelInteraction] = []

    public init(_ action: VercelAction) { facts = VercelFacts(action: action.rawValue) }
}
