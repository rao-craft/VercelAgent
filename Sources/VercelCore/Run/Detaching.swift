import Foundation

/// Starts a process that outlives the call that started it, and later asks after it: the door a sign-in the person
/// finishes in the browser goes through, so tests start a stand-in or nothing at all.
public protocol Detaching: Sendable {
    /// Starts `command` on its own, its standard input closed and both its streams written into the file `log`.
    func start(_ command: Command, log: String) throws -> DetachedProcess
    /// Whether `process` is still running: the same process, not another that took its id since.
    func alive(_ process: DetachedProcess) -> Bool
    /// Ends `process` and what it started, when it is still the one that was started.
    func end(_ process: DetachedProcess)
}
