import Foundation

/// A live workspace starts restricted. Trust is intentionally scoped to the open workspace view.
enum WorkspaceTrust: Equatable, Sendable {
    case restricted, trusted

    enum Operation {
        case inspect, edit, runProjectCode, transferSource, runAgentTools

        var allowedInRestrictedWorkspace: Bool {
            switch self {
            case .inspect, .edit: return true
            case .runProjectCode, .transferSource, .runAgentTools: return false
            }
        }
    }

    func require(_ operation: Operation) throws {
        guard self == .trusted || operation.allowedInRestrictedWorkspace else { throw Restricted() }
    }

    struct Restricted: LocalizedError {
        var errorDescription: String? { "Trust this workspace before running its code or sharing project files." }
    }
}
