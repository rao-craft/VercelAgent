import Foundation

/// Watches a deployment to its end. Going live on Vercel is a push; whether it went live is known only when the
/// deployment that push made is ready or has failed, so this is the agent's main work.
///
/// PIN: THE CLOCK IS HANDED IN. Every wait and every reading of the time goes through `VercelClock`, so a test watches
/// ten minutes of building in no time, and the limit is the call's, never one kept here.
struct Watcher: Sendable {
    let cli: VercelCLI
    let clock: any VercelClock
    let note: @Sendable (String) -> Void
    /// The seconds between two readings.
    var poll: Double = 5

    static let inProgress: Set<String> = ["QUEUED", "INITIALIZING", "BUILDING"]

    /// The newest deployment a commit made, looked for until `window` seconds have gone: a push takes a moment to
    /// become a deployment. Nil when none came.
    func deployment(of commit: String, key: String, project: String, scope: String?, window: Double) async throws -> DeploymentRow? {
        let start = clock.now()
        while true {
            if let found = try await cli.deployments(of: project, scope: scope, meta: "\(key)=\(commit)", limit: 5).first { return found }
            if clock.now().timeIntervalSince(start) + poll > window { return nil }
            note("vercel: no deployment for \(commit.prefix(7)) yet")
            try await clock.sleep(poll)
        }
    }

    /// The deployment read until it is no longer queued or building, or until `seconds` have gone.
    func settle(_ deployment: String, scope: String?, seconds: Double) async throws -> (record: InspectRecord, waited: Double, timedOut: Bool) {
        let start = clock.now()
        var last = ""
        while true {
            let record = try await cli.inspect(deployment, scope: scope)
            let state = record.readyState ?? "QUEUED"
            let waited = clock.now().timeIntervalSince(start)
            if state != last {
                note("vercel: \(record.id) is \(state.lowercased())")
                last = state
            }
            if !Self.inProgress.contains(state) { return (record, waited, false) }
            if waited + poll > seconds { return (record, waited, true) }
            try await clock.sleep(poll)
        }
    }
}
