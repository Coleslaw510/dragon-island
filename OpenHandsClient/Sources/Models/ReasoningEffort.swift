import Foundation

/// Mirrors the server's `reasoning_effort` values. The server applies this to
/// every reasoning-capable model, so the app offers the same five choices.
enum ReasoningEffort: String, CaseIterable, Identifiable {
    case none
    case low
    case medium
    case high
    case xhigh

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "None"
        case .low: return "Low"
        case .medium: return "Medium"
        case .high: return "High"
        case .xhigh: return "Extra high"
        }
    }

    var subtitle: String {
        switch self {
        case .none: return "No extra thinking"
        case .low: return "Fast answers"
        case .medium: return "Balanced"
        case .high: return "Deeper reasoning"
        case .xhigh: return "Maximum effort"
        }
    }

    var symbol: String {
        switch self {
        case .none: return "bolt.slash"
        case .low: return "bolt"
        case .medium: return "bolt.horizontal"
        case .high: return "brain"
        case .xhigh: return "brain.head.profile"
        }
    }
}
