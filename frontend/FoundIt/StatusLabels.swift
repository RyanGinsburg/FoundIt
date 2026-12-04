import SwiftUI

/// Human-friendly text for the status codes the server sends.

extension Item {
    var isLost: Bool { type == "lost" }
    var isActive: Bool { status == "active" }

    var typeText: String { isLost ? "Lost" : "Found" }

    var statusText: String {
        switch status {
        case "returned": return isLost ? "Recovered" : "Returned"
        case "active": return isLost ? "Still looking" : "Waiting for owner"
        default: return status?.capitalized ?? ""
        }
    }
}

extension Claim {
    /// Pass asFinder: true when showing a claim someone made on MY found item.
    func statusText(asFinder: Bool) -> String {
        switch status {
        case "pending":
            return asFinder ? "Needs your review" : "Waiting for finder"
        case "approved":
            return "Approved"
        case "declined":
            return "Declined"
        case "self_pickup":
            if asFinder { return "Owner will pick it up" }
            return custodyType == "desk" ? "Pick up at desk" : "Pick up where it was found"
        case "withdrawn":
            return asFinder ? "Withdrawn by owner" : "Withdrawn"
        default:
            return status.capitalized
        }
    }

    var statusColor: Color {
        switch status {
        case "pending": return Theme.accent
        case "approved", "self_pickup": return .green
        case "declined": return .red
        default: return .secondary
        }
    }
}

/// Small rounded label, e.g. a "Lost" or "Found" badge.
struct Badge: View {
    let text: String
    var color: Color = Theme.primary

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }
}
