import Foundation

/// Finds a tool by its name on the PATH of the environment the agent was started in: never a path written here. A host
/// hands an agent the person's login PATH, so what is found is what the person's own terminal would run.
public struct ToolFinder: Sendable {
    public let path: String
    public let isExecutable: @Sendable (String) -> Bool

    public init(environment: [String: String] = ProcessInfo.processInfo.environment,
                isExecutable: @escaping @Sendable (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }) {
        path = environment["PATH"] ?? ""
        self.isExecutable = isExecutable
    }

    public func find(_ name: String) -> String? {
        for folder in path.split(separator: ":") where !folder.isEmpty {
            let candidate = (String(folder) as NSString).appendingPathComponent(name)
            if isExecutable(candidate) { return candidate }
        }
        return nil
    }
}
