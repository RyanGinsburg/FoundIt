import SwiftUI

/// The app's main screen after logging in.
struct MainTabView: View {
    enum Tab: String, Hashable { case home, map, chats, profile }

    @State private var selectedTab = MainTabView.initialTab
    /// Chats with a message you haven't opened yet.
    @State private var unreadChats = 0
    /// Claims on your found items waiting for you to approve or decline.
    @State private var claimsToReview = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeView()
                .tabItem { Label("Home", systemImage: "house.fill") }
                .tag(Tab.home)

            CampusMapView()
                .tabItem { Label("Map", systemImage: "mappin.and.ellipse") }
                .tag(Tab.map)

            MessageView()
                .tabItem { Label("Chats", systemImage: "bubble.left.and.text.bubble.right") }
                .badge(unreadChats)
                .tag(Tab.chats)

            AccountView()
                .tabItem { Label("Profile", systemImage: "person") }
                .badge(claimsToReview)
                .tag(Tab.profile)
        }
        .tint(Theme.primary)
        .task {
            // Keep the badges fresh while the app is open
            while !Task.isCancelled {
                await refreshBadges()
                try? await Task.sleep(for: .seconds(20))
            }
        }
        .onChange(of: selectedTab) { Task { await refreshBadges() } }
        .onReceive(NotificationCenter.default.publisher(for: .badgesChanged)) { _ in
            Task { await refreshBadges() }
        }
    }

    private func refreshBadges() async {
        // The server keeps at most one unread new_message notification per chat
        if let unread = try? await APIClient.shared.notifications(unreadOnly: true) {
            unreadChats = unread.filter { $0.type == "new_message" }.count
        }
        if let received = try? await APIClient.shared.receivedClaims() {
            claimsToReview = received.filter { $0.status == "pending" }.count
        }
    }

    /// Debug builds can open on a given tab: launch with `-startTab chats`.
    private static var initialTab: Tab {
        #if DEBUG
        if let name = UserDefaults.standard.string(forKey: "startTab"), let tab = Tab(rawValue: name) {
            return tab
        }
        #endif
        return .home
    }
}

extension String: @retroactive Identifiable {
    public var id: String { self }
}
