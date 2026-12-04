import SwiftUI

struct HomeView: View {
    var onViewAll: () -> Void = {}       // "View all" -> My Reports tab
    var onReportLost: () -> Void = {}    // "Lost Something" button
    var onReportFound: () -> Void = {}   // "Found Something" button

    @Environment(AuthManager.self) private var auth
    @State private var showNotifications = false
    @State private var hasUnreadNotifications = false
    @State private var reports: [Item] = []
    @State private var loaded = false
    @State private var loadError: String?

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    private var firstName: String {
        auth.userName.split(separator: " ").first.map(String.init) ?? auth.userName
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text("Hi \(firstName) 👋")
                        .font(.title.bold())
                    if let loadError { Text(loadError).foregroundStyle(.red) }
                    quickActions
                    recentSection
                }
                .padding()
            }
            .task { await load() }
            .refreshable { await load() }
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
                    .accessibilityLabel(hasUnreadNotifications ? "Notifications, unread" : "Notifications")
                }
            }
            .sheet(isPresented: $showNotifications, onDismiss: { Task { await load() } }) {
                HomeNotificationsSheet()
                    .presentationDetents([.medium, .large])
            }
        }
    }

    private func load() async {
        do {
            reports = try await APIClient.shared.myItems()
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
        loaded = true
    }

    // MARK: - Sections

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
                Text("My Recent Reports")
                    .font(.headline)
                Spacer()
                if !reports.isEmpty {
                    Button("View all", action: onViewAll)
                        .font(.subheadline.weight(.semibold))
                        .tint(Theme.primary)
                }
            }

            if loaded && reports.isEmpty && loadError == nil {
                Text("No reports yet. Report a lost or found item to get started.")
                    .foregroundStyle(.secondary)
            }
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(reports.prefix(4)) { item in
                    NavigationLink {
                        ReportDetail(item: item)
                    } label: {
                        HomeReportCard(item: item)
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

/// One of the user's own reports on the Home screen.
struct HomeReportCard: View {
    let item: Item

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(.secondarySystemBackground))
                if let photo = item.photos?.first {
                    AuthImage(path: photo.url)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                } else {
                    Image(systemName: item.categorySymbol)
                        .font(.system(size: 36))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(height: 100)
            .clipped()

            HStack {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Badge(text: item.typeText, color: item.typeColor)
            }
            Text("\(item.location ?? "") • \(item.dateText)")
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
    @State private var notifications: [AppNotification] = []
    @State private var error: String?
    var body: some View {
        NavigationStack {
            List {
                if let error { Text(error).foregroundStyle(.red) }
                if notifications.isEmpty && error == nil { Text("No notifications") }
                ForEach(notifications) { notification in Text(notification.text) }
            }.navigationTitle("Notifications")
            .task { do { notifications = try await APIClient.shared.notifications() } catch { self.error = error.localizedDescription } }
        }
    }
}

#Preview {
    HomeView()
        .environment(AuthManager())
}
