import SwiftUI

/// The Home tab: your own lost and found reports. Nobody else's items are shown:
/// FoundIt matches reports privately instead of letting people browse.
struct HomeView: View {
    enum Filter: String, CaseIterable { case all = "All", found = "Found", lost = "Lost", active = "Active" }

    @Environment(AuthManager.self) private var auth
    @State private var reports: [Item] = []
    /// Claims on my found items, by item id (for the "2 claims" pill).
    @State private var claimsByItem: [Int: [Claim]] = [:]
    @State private var filter = Filter.all
    @State private var search = ""
    @State private var loaded = false
    @State private var loadError: String?
    @State private var hasUnreadNotifications = false
    @State private var showNotifications = false
    @State private var showReportChoice = false
    @State private var reportSheet: String?

    private let columns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

    private var firstName: String {
        auth.userName.split(separator: " ").first.map(String.init) ?? auth.userName
    }

    private var shown: [Item] {
        reports.filter { item in
            switch filter {
            case .all: break
            case .found: if item.isLost { return false }
            case .lost: if !item.isLost { return false }
            case .active: if !item.isActive { return false }
            }
            return search.isEmpty
                || item.title.localizedCaseInsensitiveContains(search)
                || (item.location ?? "").localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    if !reports.isEmpty {
                        SearchField(prompt: "Search your reports", text: $search)
                        chips
                    }
                    content
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 90)   // room for the Report button
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Theme.background)
            .overlay(alignment: .bottomTrailing) {
                if !reports.isEmpty {
                    Button {
                        showReportChoice = true
                    } label: {
                        Label("Report", systemImage: "plus")
                    }
                    .buttonStyle(PrimaryButtonStyle(fullWidth: false))
                    .shadow(color: .black.opacity(0.4), radius: 10, y: 4)
                    .padding(20)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .task { await load() }
            .refreshable { await load() }
            .confirmationDialog("Report an item", isPresented: $showReportChoice, titleVisibility: .visible) {
                Button("I lost something") { reportSheet = "lost" }
                Button("I found something") { reportSheet = "found" }
            }
            .sheet(item: $reportSheet) { kind in
                ReportForm(lost: kind == "lost") { Task { await load() } }
            }
            .sheet(isPresented: $showNotifications, onDismiss: {
                Task { await load() }
                NotificationCenter.default.post(name: .badgesChanged, object: nil)
            }) {
                HomeNotificationsSheet()
                    .presentationDetents([.medium, .large])
            }
        }
    }

    // MARK: - Sections

    private var header: some View {
        HStack(alignment: .center) {
            Text("Hi \(firstName) 👋")
                .font(.system(size: 30, weight: .heavy))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer()
            Button {
                showNotifications = true
            } label: {
                Image(systemName: "bell")
                    .font(.title2)
                    .foregroundStyle(.white)
                    .overlay(alignment: .topTrailing) {
                        if hasUnreadNotifications {
                            Circle()
                                .fill(Theme.primary)
                                .frame(width: 10, height: 10)
                                .offset(x: 3, y: -2)
                        }
                    }
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(hasUnreadNotifications ? "Notifications, unread" : "Notifications")
        }
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Filter.allCases, id: \.self) { option in
                    Chip(title: option.rawValue, selected: filter == option) { filter = option }
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let loadError {
            VStack(alignment: .leading, spacing: 10) {
                Text(loadError).foregroundStyle(.red)
                Button("Try again") { Task { await load() } }
                    .buttonStyle(SecondaryButtonStyle(fullWidth: false))
            }
        }

        if loaded && reports.isEmpty && loadError == nil {
            emptyState
        } else if !reports.isEmpty {
            HStack(alignment: .firstTextBaseline) {
                Text("Your reports")
                    .font(.title3.weight(.semibold))
                Spacer()
                Text("\(shown.count)")
                    .foregroundStyle(Theme.textSecondary)
            }

            if shown.isEmpty {
                Text(search.isEmpty ? "No \(filter.rawValue.lowercased()) reports." : "No reports match \"\(search)\".")
                    .foregroundStyle(Theme.textSecondary)
            }

            LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
                ForEach(shown) { item in
                    NavigationLink {
                        ReportDetail(item: item)
                    } label: {
                        ReportCard(item: item, claims: claimsByItem[item.id] ?? [])
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 14) {
            LogoMark(size: 52)
            Text("Lost or found something?")
                .font(.title2.bold())
            Text("Report it and FoundIt matches lost and found items for you. Only you can see your reports.")
                .foregroundStyle(Theme.textSecondary)
            Button("I lost something") { reportSheet = "lost" }
                .buttonStyle(PrimaryButtonStyle())
                .padding(.top, 6)
            Button("I found something") { reportSheet = "found" }
                .buttonStyle(SecondaryButtonStyle())
        }
        .padding(20)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 24))
    }

    // MARK: - Loading

    private func load() async {
        do {
            reports = try await APIClient.shared.myItems()
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
        loaded = true
        if let received = try? await APIClient.shared.receivedClaims() {
            claimsByItem = Dictionary(grouping: received, by: { $0.item.id })
        }
        if let unread = try? await APIClient.shared.notifications(unreadOnly: true) {
            hasUnreadNotifications = !unread.isEmpty
        }
    }
}

// MARK: - Report card

/// One of your reports, in the design's card style: square picture, FOUND/LOST
/// badge, title, and "where · when".
struct ReportCard: View {
    let item: Item
    let claims: [Claim]

    /// Claims that are still in play (not declined or withdrawn).
    private var openClaims: [Claim] {
        claims.filter { ["pending", "approved", "self_pickup"].contains($0.status) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Theme.surface
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    if let photo = item.photos?.first {
                        AuthImage(path: photo.url)
                    } else {
                        Image(systemName: item.categorySymbol)
                            .font(.system(size: 40))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .opacity(item.isActive ? 1 : 0.55)
                .overlay(alignment: .topLeading) {
                    TypeBadge(item: item).padding(10)
                }
                .overlay(alignment: .bottomTrailing) {
                    if !openClaims.isEmpty { claimsPill.padding(8) }
                }

            Text(item.title)
                .font(.system(size: 18, weight: .bold))
                .lineLimit(1)
            Text("\(item.location ?? "") · \(APITime.relative(item.createdAt))")
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
            if !item.isActive {
                Label(item.statusText, systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.primary)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// e.g. "(R)(J) 2 claims", or "Chatting" once a claim is approved.
    private var claimsPill: some View {
        HStack(spacing: 6) {
            HStack(spacing: -8) {
                ForEach(openClaims.prefix(2), id: \.id) { claim in
                    Text(String((claim.claimant?.name ?? "?").prefix(1)).uppercased())
                        .font(.caption2.weight(.bold))
                        .frame(width: 22, height: 22)
                        .background(Theme.lostBadge, in: Circle())
                        .overlay(Circle().stroke(Theme.overlay, lineWidth: 2))
                }
            }
            Text(openClaims.contains { $0.status == "approved" } ? "Chatting"
                 : openClaims.count == 1 ? "1 claim" : "\(openClaims.count) claims")
                .font(.footnote.weight(.medium))
        }
        .padding(.leading, 4)
        .padding(.trailing, 10)
        .padding(.vertical, 4)
        .background(Theme.overlay.opacity(0.9), in: Capsule())
        .foregroundStyle(.white)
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
                Circle().fill(Theme.primary).frame(width: 8, height: 8).padding(.top, 6)
            }
        }
        .contentShape(Rectangle())
    }
}


#Preview {
    HomeView()
        .environment(AuthManager())
}
