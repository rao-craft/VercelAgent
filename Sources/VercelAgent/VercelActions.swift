//  WHAT: What each of vercel's actions is, as Granite's declaration says it: built from the action enum the run switches
//        on (`VercelAction`), whether it changes anything (`acts`), the phase each is the default in (the run's own
//        `VercelMoment.action`), and the fields it reads and requires, the kinds it makes and the keys its answer gives
//        (`VercelAction+Declaration`, the tables the run reads); and the public prefixes a variable's type is chosen by,
//        as a table, from `EnvRule`.
//  PIN:  NO SECOND COPY (2026-12-06). Every value is read from a table the run uses. Granite holds each answer to it at
//        the door every call passes, so a drift is refused in VercelActionsTests before it ships.

import GraniteAgents
import VercelCore

/// vercel's declared actions and the table they know.
enum VercelActions {
    /// The prefixes that make a variable's name public, read from `name`: `env-set` sets such a variable as the rule
    /// says, `config` for every target, never a secret.
    static let prefixes = AgentReference(name: "prefixes", by: "prefix", from: [VercelField.name.rawValue],
                                         rows: EnvRule.publicPrefixes.map { prefix in
                                             AgentReference.Row(prefix, answers: VercelFacts.CodingKeys.envs.stringValue,
                                                                EnvRule.plan(name: prefix, targets: EnvRule.targets).map { ["type": $0.type] })
                                         })

    /// One action for each the run does, in its order.
    static let all: [AgentAction] = VercelAction.allCases.map(action)

    static func action(_ vercel: VercelAction) -> AgentAction {
        AgentAction(vercel.rawValue, vercel.acts ? .acts : .looks,
                    reads: vercel.reads.map(\.rawValue),
                    required: vercel.required.map(\.key.rawValue),
                    knows: vercel == .envSet ? [prefixes.name] : [],
                    gives: vercel.gives.map(\.stringValue), mayGive: vercel.mayGive.map(\.stringValue),
                    makes: vercel.makes.map(\.rawValue),
                    defaultIn: VercelMoment.allCases.filter { $0.action == vercel }.compactMap { AgentPhase(rawValue: $0.rawValue) })
    }
}
