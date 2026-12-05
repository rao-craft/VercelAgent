import Foundation

/// The folder's own link to a Vercel project, as `vercel link` writes it: `.vercel/project.json`.
public struct FolderLink: Codable, Sendable, Equatable {
    public var projectId: String
    public var orgId: String
    public var projectName: String?

    public static func path(in directory: String) -> String { (directory as NSString).appendingPathComponent(".vercel/project.json") }

    public static func read(_ directory: String?) -> FolderLink? {
        guard let directory, let data = FileManager.default.contents(atPath: path(in: directory)) else { return nil }
        return try? JSONDecoder().decode(FolderLink.self, from: data)
    }
}
