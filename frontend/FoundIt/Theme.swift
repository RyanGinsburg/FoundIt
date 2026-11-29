import SwiftUI

enum Theme {
    static let primary = Color(red: 0.10, green: 0.42, blue: 0.85)
    static let accent = Color(red: 0.98, green: 0.60, blue: 0.20)

    static let gradient = LinearGradient(
        colors: [Color(red: 0.10, green: 0.42, blue: 0.85),
                 Color(red: 0.32, green: 0.68, blue: 0.96)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

/// Placeholder logo until a real one exists.
struct LogoMark: View {
    var size: CGFloat = 32

    var body: some View {
        ZStack {
            Circle().fill(Theme.gradient)
            Image(systemName: "magnifyingglass")
                .font(.system(size: size * 0.5, weight: .bold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
    }
}
