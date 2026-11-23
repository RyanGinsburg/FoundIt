import SwiftUI

/// Hook up navigation with the closures below
struct HomeView: View {
    var onViewAll: () -> Void = {}                 // "View all" -> switch to Browse
    var onReportLost: () -> Void = {}              // "Lost Something" button
    var onReportFound: () -> Void = {}             // "Found Something" button
    var onSelectItem: (HomeRecentItem) -> Void = { _ in }  // tapping a recent found

    @Environment(AuthManager.self) private var auth
    @State private var showNotifications = false

    // Placeholder data. Replace with real data when the database exists.
    private let itemsReturned = 1200
    private let hasUnreadNotifications = true
    private let recentFounds = HomeRecentItem.samples

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    private var firstName: String {
        auth.userName.split(separator: " ").first.map(String.init) ?? auth.userName
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    greeting
                    quickActions
                    recentSection
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 8) {
                        LogoMark(size: 30)
                        Text("FoundIt")
                            .font(.system(.title3, design: .rounded, weight: .heavy))
                            .foregroundStyle(Theme.primary)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showNotifications = true
                    } label: {
                        Image(systemName: "bell")
                            .overlay(alignment: .topTrailing) {
                                if hasUnreadNotifications {
                                    Circle()
                                        .fill(.red)
                                        .frame(width: 9, height: 9)
                                        .offset(x: 3, y: -3)
                                }
                            }
                    }
                    .tint(Theme.primary)
                }
            }
            .sheet(isPresented: $showNotifications) {
                HomeNotificationsSheet()
                    .presentationDetents([.medium])
            }
        }
    }

    // MARK: - Sections

    private var greeting: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Hi \(firstName) 👋")
                .font(.title.bold())

            HStack(spacing: 10) {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(Theme.primary)
                Text("\(itemsReturned.formatted())+ items returned through FoundIt")
                    .font(.subheadline.weight(.medium))
                Spacer(minLength: 0)
            }
            .padding(14)
            .background(Theme.primary.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private var quickActions: some View {
        HStack(spacing: 12) {
            Button(action: onReportLost) {
                HomeQuickActionButton(title: "Lost Something",
                                      symbol: "questionmark.circle.fill",
                                      color: Theme.accent)
            }
            .buttonStyle(.plain)

            Button(action: onReportFound) {
                HomeQuickActionButton(title: "Found Something",
                                      symbol: "hand.raised.fill",
                                      color: Theme.primary)
            }
            .buttonStyle(.plain)
        }
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Recent Founds")
                    .font(.headline)
                Spacer()
                Button("View all", action: onViewAll)
                    .font(.subheadline.weight(.semibold))
                    .tint(Theme.primary)
            }

            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(recentFounds) { item in
                    Button {
                        onSelectItem(item)
                    } label: {
                        HomeItemCard(item: item)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: - Supporting views

struct HomeQuickActionButton: View {
    let title: String
    let symbol: String
    let color: Color

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.title)
            Text(title)
                .font(.subheadline.weight(.semibold))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .background(color.gradient, in: RoundedRectangle(cornerRadius: 16))
    }
}

/// Small stand-in model just for the Home preview cards.
/// Swap for the real found-item model later.
struct HomeRecentItem: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let location: String
    let timeAgo: String
    let symbol: String   // SF Symbol stand-in for a photo

    static let samples: [HomeRecentItem] = [
        HomeRecentItem(name: "Water Bottle", location: "Olin Library", timeAgo: "3 wks ago", symbol: "waterbottle"),
        HomeRecentItem(name: "Laptop", location: "Duffield Hall", timeAgo: "2 wks ago", symbol: "laptopcomputer"),
        HomeRecentItem(name: "Keys", location: "Collegetown", timeAgo: "5 days ago", symbol: "key.fill"),
        HomeRecentItem(name: "Backpack", location: "Ho Plaza", timeAgo: "2 days ago", symbol: "backpack.fill"),
    ]
}

struct HomeItemCard: View {
    let item: HomeRecentItem

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(.secondarySystemBackground))
                Image(systemName: item.symbol)
                    .font(.system(size: 36))
                    .foregroundStyle(.secondary)
            }
            .frame(height: 100)

            Text(item.name)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
            Text("\(item.location) • \(item.timeAgo)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(10)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(.separator), lineWidth: 0.5))
    }
}

struct HomeNotificationsSheet: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView("No new notifications",
                                   systemImage: "bell.slash",
                                   description: Text("We'll let you know when someone claims or matches an item."))
                .navigationTitle("Notifications")
                .navigationBarTitleDisplayMode(.inline)
        }
    }
}

#Preview {
    HomeView()
        .environment(AuthManager())
}
