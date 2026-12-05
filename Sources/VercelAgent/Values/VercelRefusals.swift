import Foundation
import GraniteAgents
import VercelCore

/// The Vercel agent's refusals as the answer standard counts them, by whose it is to fix: `device` is the person's to
/// install, `reach` is tried again once the reason is gone (signed out, the network, a call that gave no answer), and
/// `call` is the model's to correct, so it changes the call instead of repeating it.
extension VercelError: AgentRefusing {
    public var refusal: AgentRefusal {
        switch self {
        case .device(let reason): return AgentRefusal(.device, reason)
        case .reach(let reason): return AgentRefusal(.reach, reason)
        case .call(let reasons): return AgentRefusal(.call, reasons)
        }
    }
}
