import Foundation

/// A process started on its own (`Detaching`): its id, and when the system says it started, which tells it from a
/// later process given the same id.
public struct DetachedProcess: Codable, Sendable, Equatable {
    public var pid: Int32
    /// Seconds since 1970, as the system keeps the process's start; nil when it could not be read.
    public var started: Double?

    public init(pid: Int32, started: Double?) { self.pid = pid; self.started = started }
}
