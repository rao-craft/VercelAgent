import Foundation

/// The routes the agent keeps: for each folder it has worked in, the team and project its calls went to. One file,
/// `routes.json`, in the folder the host keeps for the agent, on this Mac only: so a folder routed once is never asked
/// about again, and nothing is written into the project.
public struct Routes: Codable, Sendable, Equatable {
    public struct Kept: Codable, Sendable, Equatable {
        public var team: String
        public var project: String
        public var at: String
    }

    public var format = "vercel-routes/1"
    public var folders: [String: Kept] = [:]

    public init() {}

    static func file(_ support: String) -> String { (support as NSString).appendingPathComponent("routes.json") }

    public static func read(_ support: String?) -> Routes {
        guard let support, let data = FileManager.default.contents(atPath: file(support)), let routes = try? JSONDecoder().decode(Routes.self, from: data) else { return Routes() }
        return routes
    }

    /// Keeps the route a call resolved for a folder. With no folder of the agent's own, nothing is kept.
    public static func keep(folder: String?, team: String, project: String, in support: String?, at: Date) {
        guard let support, let folder else { return }
        var routes = read(support)
        if let kept = routes.folders[folder], kept.team == team, kept.project == project { return }
        routes.folders[folder] = Kept(team: team, project: project, at: ISO8601DateFormatter().string(from: at))
        try? FileManager.default.createDirectory(atPath: support, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(routes) { try? data.write(to: URL(fileURLWithPath: file(support)), options: .atomic) }
    }
}
