import Foundation

/// Who is signed in, and the teams they can act in.
public struct Who: Sendable, Equatable {
    public struct Team: Sendable, Equatable { public var id: String; public var slug: String }
    public var user: String
    /// The team the CLI would act in when nothing else says; nil when it names none.
    public var team: String?
    public var teams: [Team]

    init(_ record: WhoRecord) {
        user = record.username ?? ""
        team = record.team?.slug
        teams = (record.teams ?? []).compactMap { team in team.slug.map { Team(id: team.id ?? $0, slug: $0) } }
        if teams.isEmpty, let slug = record.team?.slug { teams = [Team(id: record.team?.id ?? slug, slug: slug)] }
    }

    func slug(_ said: String) -> String? { teams.first { $0.slug == said || $0.id == said }?.slug }
}

/// Where a call goes: the team, the project, and why.
public struct Route: Sendable, Equatable {
    public var team: String?
    public var project: String?
    public var why: String
}

/// Team and project, resolved in a fixed order: what the call says; the folder's own link; the route kept for the
/// folder; the project whose connected repository is the folder's remote. Two candidates left is a refusal that lists
/// them. It never guesses.
struct Router: Sendable {
    let cli: VercelCLI
    let git: GitFolder
    let who: Who
    let directory: String?
    let support: String?

    func resolve(team askedTeam: String?, project askedProject: String?, needsProject: Bool, mayCreate: Bool = false) async throws -> Route {
        var team: String?
        if let askedTeam {
            guard let slug = who.slug(askedTeam) else {
                throw VercelError.call("\(who.user) is not in a team `\(askedTeam)`: the teams are \(Self.list(who.teams.map(\.slug))). Say one of them in `team`.")
            }
            team = slug
        }
        var project = askedProject
        var why = askedProject == nil ? "" : "the call names it"
        if let link = FolderLink.read(directory) {
            let linked = link.projectName ?? link.projectId
            if project == nil {
                project = linked
                why = "the folder's own link (.vercel/project.json)"
            }
            if team == nil, project == linked || project == link.projectId { team = who.slug(link.orgId) }
        }
        if let directory, let kept = Routes.read(support).folders[directory] {
            if project == nil {
                project = kept.project
                why = "the route kept for this folder"
            }
            if team == nil, project == kept.project { team = who.slug(kept.team) }
        }
        if project == nil, let remote = await git.remote() {
            var found: [(team: String, project: String)] = []
            for slug in team.map({ [$0] }) ?? who.teams.map(\.slug) {
                for candidate in try await cli.projects(scope: slug) where Self.connected(candidate, to: remote) { found.append((slug, candidate.name)) }
            }
            if found.count > 1 {
                throw VercelError.call("\(found.count) projects are connected to this folder's repository (\(remote.path)): \(Self.list(found.map { "\($0.team)/\($0.project)" })). Say which in `project` (and `team`).")
            }
            if let only = found.first {
                (team, project) = (only.team, only.project)
                why = "its repository is this folder's remote (\(remote.path))"
            }
        }
        if team == nil, let project {
            if who.teams.count == 1 {
                team = who.teams[0].slug
            } else {
                var holders: [String] = []
                for slug in who.teams.map(\.slug) where try await cli.project(project, scope: slug) != nil { holders.append(slug) }
                if holders.count > 1 {
                    throw VercelError.call("\(holders.count) teams have a project `\(project)`: \(Self.list(holders)). Say which in `team`.")
                }
                guard let only = holders.first else {
                    if mayCreate {
                        throw VercelError.call("`\(project)` is in no team yet, and `create: true` makes it in one: say which in `team` (\(Self.list(who.teams.map(\.slug)))).")
                    }
                    throw VercelError.call("No team of \(who.user) has a project `\(project)` (teams: \(Self.list(who.teams.map(\.slug)))). Name a project that is there, or `link` with `create: true` to make it.")
                }
                team = only
            }
        }
        if project == nil, needsProject {
            throw VercelError.call("No Vercel project is known for this folder: it has no link (.vercel/project.json), no route is kept for it, and no project in \(Self.list(who.teams.map(\.slug))) is connected to its repository. Name it in `project` (and `team`), or `link` the folder.")
        }
        if team == nil, who.teams.count == 1 { team = who.teams[0].slug }
        return Route(team: team, project: project, why: why)
    }

    static func connected(_ project: ProjectRecord, to remote: GitRemote) -> Bool {
        guard let link = project.link, let org = link.org, let repo = link.repo else { return false }
        return org.lowercased() == remote.owner.lowercased() && repo.lowercased() == remote.name.lowercased()
            && (link.type.map { $0.lowercased().contains(remote.kind) || remote.kind.contains($0.lowercased()) } ?? true)
    }

    static func list(_ names: [String]) -> String { names.map { "`\($0)`" }.joined(separator: ", ") }
}
