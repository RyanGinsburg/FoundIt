import SwiftUI

/// FoundIt's colors, taken from the hi-fi Figma design. The app is always dark.
enum Theme {
    /// Accent green: Report button, selected tab, links, FOUND badge. Put black text on it.
    static let primary = Color(hex: 0x7ADB95)
    /// Orange for things that need attention: pending claims, counts.
    static let accent = Color(hex: 0xF5A05A)

    static let background = Color.black
    /// Raised surfaces: cards, list rows, chat bubbles from the other person.
    static let surface = Color(hex: 0x1C1C1E)
    /// Controls: search bar, unselected chips, text fields.
    static let control = Color(hex: 0x414141)
    /// Dark pill drawn over photos (e.g. "2 claims").
    static let overlay = Color(hex: 0x131313)
    static let lostBadge = Color(hex: 0x5A5B55)
    static let selectedChip = Color(hex: 0xF1F1F1)
    static let textSecondary = Color(hex: 0xA0A0A0)
    /// Text and icons drawn on top of `primary`.
    static let onPrimary = Color.black

    static let gradient = LinearGradient(
        colors: [Color(hex: 0x7ADB95), Color(hex: 0x4FB874)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

extension Color {
    /// Color(hex: 0x7ADB95)
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// Placeholder logo until a real one exists.
struct LogoMark: View {
    var size: CGFloat = 32

    var body: some View {
        ZStack {
            Circle().fill(Theme.gradient)
            Image(systemName: "magnifyingglass")
                .font(.system(size: size * 0.5, weight: .bold))
                .foregroundStyle(Theme.onPrimary)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Buttons

/// Green capsule with black text, like the design's "Report" button.
struct PrimaryButtonStyle: ButtonStyle {
    var fullWidth = true
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .padding(.vertical, 14)
            .padding(.horizontal, 22)
            .background(isEnabled ? Theme.primary : Theme.control, in: Capsule())
            .foregroundStyle(isEnabled ? Theme.onPrimary : Theme.textSecondary)
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

/// Gray capsule with white text, for secondary actions.
struct SecondaryButtonStyle: ButtonStyle {
    var fullWidth = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .padding(.vertical, 14)
            .padding(.horizontal, 22)
            .background(Theme.control, in: Capsule())
            .foregroundStyle(.white)
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

extension View {
    /// A full-width button row inside a List or Form, without the gray row behind it.
    func buttonRow() -> some View {
        self
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
    }
}

// MARK: - Chips and search

/// A filter pill. Selected: white with black text. Otherwise gray with white text.
struct Chip: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.body.weight(.medium))
                .padding(.horizontal, 18)
                .padding(.vertical, 9)
                .background(selected ? Theme.selectedChip : Theme.control, in: Capsule())
                .foregroundStyle(selected ? Color.black : Color.white)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Rounded gray search bar with a magnifying glass.
struct SearchField: View {
    let prompt: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Theme.textSecondary)
            TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Theme.textSecondary))
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.textSecondary)
                }
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .background(Theme.control, in: Capsule())
    }
}
