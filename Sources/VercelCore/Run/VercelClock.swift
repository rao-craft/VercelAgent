import Foundation

/// The time, and a wait. The watch reads both through this, so its tests run on a clock that jumps.
public protocol VercelClock: Sendable {
    func now() -> Date
    func sleep(_ seconds: Double) async throws
}

public struct SystemClock: VercelClock {
    public init() {}
    public func now() -> Date { Date() }
    public func sleep(_ seconds: Double) async throws { try await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000)) }
}
