import Foundation

/// What a run says as it goes. Its progress reaches the host as notes (`host.note`); the frame carries the answer.
public enum VercelFrame: Sendable {
    case answered(VercelResult)

    public var result: VercelResult? {
        if case .answered(let result) = self { return result }
        return nil
    }
}
