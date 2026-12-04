import SwiftUI

/// Human-friendly text for the status codes the server sends.

extension Item {
    var isLost: Bool { type == "lost" }
    var isActive: Bool { status == "active" }

    var typeText: String { isLost ? "Lost" : "Found" }
    var typeColor: Color { isLost ? Theme.lostBadge : Theme.primary }

    /// Where a found item is now, from the finder's point of view.
    var custodyText: String? {
        switch custodyType {
        case "keeping": return "You're keeping it"
        case "desk": return "Dropped off at \(deskLocation ?? "a lost-and-found desk")"
        case "left": return "Left where it was found"
        default: return nil
        }
    }

    /// Stand-in picture for a report without a photo.
    var categorySymbol: String {
        switch category {
        case "electronics": return "laptopcomputer"
        case "clothing": return "tshirt"
        case "keys": return "key.fill"
        case "wallet": return "creditcard"
        case "id_card": return "person.text.rectangle"
        case "bag": return "bag"
        case "books": return "book"
        case "jewelry": return "sparkles"
        case "water_bottle": return "waterbottle"
        default: return "shippingbox"
        }
    }

    /// "Nov 19, 2026" instead of "2026-11-19".
    var dateText: String {
        guard let date = APIDate.date(from: itemDate) else { return itemDate ?? "" }
        return date.formatted(date: .abbreviated, time: .omitted)
    }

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
        case "approved", "self_pickup": return Theme.primary
        case "declined": return .red
        default: return .secondary
        }
    }
}

/// Display names for the server's picker values.
enum Labels {
    /// "water_bottle" -> "Water Bottle"
    static func category(_ value: String) -> String {
        value.replacingOccurrences(of: "_", with: " ").capitalized
    }

    static func custody(_ value: String) -> String {
        switch value {
        case "keeping": return "I'm keeping it"
        case "desk": return "Dropped at a desk"
        case "left": return "Left where I found it"
        default: return value
        }
    }
}

/// Server timestamps look like "2026-11-22T20:15:03Z".
enum APITime {
    private static let parser = ISO8601DateFormatter()

    static func date(_ string: String?) -> Date? { string.flatMap(parser.date(from:)) }

    /// "3:42 PM" today, "Yesterday", or "Nov 19" for older.
    static func short(_ string: String?) -> String {
        guard let date = date(string) else { return "" }
        if Calendar.current.isDateInToday(date) { return date.formatted(date: .omitted, time: .shortened) }
        if Calendar.current.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f
    }()

    /// "20 min. ago", "3 days ago". "Just now" for under a minute.
    static func relative(_ string: String?) -> String {
        guard let date = date(string) else { return "" }
        if Date().timeIntervalSince(date) < 60 { return "Just now" }
        return relativeFormatter.localizedString(for: date, relativeTo: Date())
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

/// Solid FOUND / LOST label from the design: green with black text, or gray with white text.
struct TypeBadge: View {
    let item: Item

    var body: some View {
        Text(item.typeText.uppercased())
            .font(.caption.weight(.heavy))
            .tracking(0.5)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(item.isLost ? Theme.lostBadge : Theme.primary, in: RoundedRectangle(cornerRadius: 6))
            .foregroundStyle(item.isLost ? Color.white : Theme.onPrimary)
    }
}
