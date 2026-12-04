import SwiftUI

/// The app's main screen after logging in.
struct MainTabView: View {
    enum Tab: Hashable { case home, reports, claims, chats, profile }

    @State private var selectedTab = Tab.home
    /// Changing this reloads the report lists after a new report is saved.
    @State private var refreshID = UUID()
    @State private var reportSheet: String?

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeView(
                onViewAll: { selectedTab = .reports },
                onReportLost: { reportSheet = "lost" },
                onReportFound: { reportSheet = "found" }
            )
            .id(refreshID)
            .tabItem { Label("Home", systemImage: "house") }
            .tag(Tab.home)

            MyReportsView()
                .id(refreshID)
                .tabItem { Label("My Reports", systemImage: "list.bullet.rectangle") }
                .tag(Tab.reports)

            NavigationStack { ClaimsView() }
                .tabItem { Label("Claims", systemImage: "checkmark.seal") }
                .tag(Tab.claims)

            MessageView()
                .tabItem { Label("Chats", systemImage: "message") }
                .tag(Tab.chats)

            AccountView()
                .tabItem { Label("Profile", systemImage: "person") }
                .tag(Tab.profile)
        }
        .tint(Theme.primary)
        .sheet(item: $reportSheet) { kind in
            ReportForm(lost: kind == "lost") { refreshID = UUID() }
        }
    }
}

extension String: @retroactive Identifiable {
    public var id: String { self }
}
