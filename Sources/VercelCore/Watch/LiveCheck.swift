import Foundation

/// The site asked from outside, as a visitor would: the live address, then its health route. What Vercel calls ready
/// can still answer 500, so a deployment is not said to be live until its address has answered.
struct LiveCheck: Sendable {
    let http: any HTTPChecking
    var seconds: Double = 20
    /// The health route's words are kept this far.
    static let said = 600
    static let health = "/api/health"

    /// `health: false` asks the address alone: where a site stands needs no more.
    func check(_ address: String, path: String?, health asksHealth: Bool = true) async -> LiveFact {
        let root = CLIText.address(address)
        var fact = LiveFact(address: root)
        guard let url = URL(string: root) else {
            fact.error = "not an address"
            return fact
        }
        let answer = await http.get(url, seconds: seconds)
        fact.status = answer.status
        fact.error = answer.error
        guard asksHealth else { return fact }
        var route = path ?? Self.health
        if !route.hasPrefix("/") { route = "/" + route }
        var health = HealthFact(path: route)
        if let asked = URL(string: (root.hasSuffix("/") ? String(root.dropLast()) : root) + route) {
            let said = await http.get(asked, seconds: seconds)
            health.status = said.status
            health.error = said.error
            let words = said.body.trimmingCharacters(in: .whitespacesAndNewlines)
            if !words.isEmpty { health.says = words.count > Self.said ? String(words.prefix(Self.said)) + "…" : words }
        } else {
            health.error = "not an address"
        }
        fact.health = health
        return fact
    }

    /// What the check found wrong, for an answer's `problems`. A health route that is not there is not a problem
    /// unless the call named it: not every site has one.
    static func problems(_ live: LiveFact, askedPath: Bool) -> [VercelProblem] {
        var problems: [VercelProblem] = []
        if let status = live.status {
            if status >= 400 { problems.append(VercelProblem("live", "\(live.address) answers \(status): the deployment is ready and the site is not. `logs` reads its runtime errors.")) }
        } else {
            problems.append(VercelProblem("live", "\(live.address) did not answer (\(live.error ?? "no answer")): check the address, or try again in a minute."))
        }
        if let health = live.health {
            if let status = health.status {
                if status >= 500 || (status >= 400 && askedPath) {
                    problems.append(VercelProblem("health", "\(health.path) answers \(status)\(health.says.map { ": " + String($0.prefix(160)) } ?? ""). `logs` reads the runtime errors."))
                }
            } else if live.status != nil {
                problems.append(VercelProblem("health", "\(health.path) did not answer (\(health.error ?? "no answer"))."))
            }
        }
        return problems
    }
}
