import GraniteAgents

/// The Vercel agent's place in Granite's roster: an app that links this package finds the `vercel` agent by this
/// record, with nothing listed by hand.
@used @section("__DATA_CONST,__granite")
let vercelRecord: GraniteRoster.Record = { GraniteRoster.record(VercelAgent.self) }
