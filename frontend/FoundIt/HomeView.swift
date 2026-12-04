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
        if let unread = try? await APIClient.shared.notifications(unreadOnly: true) {
            hasUnreadNotifications = !unread.isEmpty
        }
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

/// The bell's sheet. Tapping a notification marks it read and opens its chat,
/// claim, or report.
struct HomeNotificationsSheet: View {
    @State private var notifications: [AppNotification] = []
    @State private var opened: AppNotification?
    @State private var loaded = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                if let error { Text(error).foregroundStyle(.red) }
                if loaded && notifications.isEmpty && error == nil {
                    Text("No notifications yet").foregroundStyle(.secondary)
                }
                ForEach(notifications) { notification in
                    Button {
                        open(notification)
                    } label: {
                        NotificationRow(notification: notification)
                    }
                    .buttonStyle(.plain)
                }
            }
            .navigationTitle("Notifications")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Mark all read") { Task { await markAllRead() } }
                        .disabled(!notifications.contains { !$0.read })
                }
            }
            .navigationDestination(item: $opened) { notification in
                destination(for: notification)
            }
            .task { await load() }
            .refreshable { await load() }
        }
    }

    @ViewBuilder
    private func destination(for notification: AppNotification) -> some View {
        if let conversationID = notification.conversationId {
            ChatThread(conversationID: conversationID, title: "Chat")
        } else if let claimID = notification.claimId {
            ClaimLoader(claimID: claimID)
        } else if let itemID = notification.itemId {
            ReportLoader(itemID: itemID)
        }
    }

    private func open(_ notification: AppNotification) {
        if notification.conversationId != nil || notification.claimId != nil || notification.itemId != nil {
            opened = notification
        }
        guard !notification.read else { return }
        if let index = notifications.firstIndex(where: { $0.id == notification.id }) {
            notifications[index].read = true
        }
        Task { try? await APIClient.shared.markNotificationRead(id: notification.id) }
    }

    private func load() async {
        do {
            notifications = try await APIClient.shared.notifications()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        loaded = true
    }

    private func markAllRead() async {
        do {
            try await APIClient.shared.markAllNotificationsRead()
            for index in notifications.indices { notifications[index].read = true }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct NotificationRow: View {
    let notification: AppNotification

    private var symbol: String {
        switch notification.type {
        case "new_match": return "sparkle.magnifyingglass"
        case "claim_received": return "hand.raised.fill"
        case "claim_approved": return "checkmark.seal.fill"
        case "claim_declined": return "xmark.seal"
        case "new_message": return "message.fill"
        case "item_returned": return "shippingbox.fill"
        case "keeping_reminder": return "clock.fill"
        default: return "bell.fill"
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(Theme.primary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(notification.text)
                    .fontWeight(notification.read ? .regular : .semibold)
                Text(APITime.short(notification.createdAt))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if !notification.read {
                Circle().fill(.red).frame(width: 8, height: 8).padding(.top, 6)
            }
        }
        .contentShape(Rectangle())
    }
}

#Preview {
    HomeView()
        .environment(AuthManager())
}
