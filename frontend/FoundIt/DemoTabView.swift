import SwiftUI

/// TEMPORARY demo shell so Login + Home can be tested on their own.
/// DELETE this file later.
struct DemoTabView: View {
    @Environment(AuthManager.self) private var auth
    @State private var selectedTab = 0
    @State private var sheetTitle: String?

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeView(
                onViewAll: { selectedTab = 1 },
                onReportLost: { sheetTitle = "Report Lost Item" },
                onReportFound: { sheetTitle = "Report Found Item" },
                onSelectItem: { _ in }
            )
            .tabItem { Label("Home", systemImage: "house") }
            .tag(0)

            demoScreen("Browse")
                .tabItem { Label("Browse", systemImage: "magnifyingglass") }
                .tag(1)

            MessageView()
                .tabItem { Label("Messages", systemImage: "message") }
                .tag(2)

            AccountView()
                .tabItem { Label("Profile", systemImage: "person") }
                .tag(3)
        }
        .tint(Theme.primary)
        .sheet(item: $sheetTitle) { title in
            Text("\(title) coming soon").font(.headline).padding()
        }
    }

    private func demoScreen(_ title: String) -> some View {
        NavigationStack {
            Text("\(title) coming soon")
                .foregroundStyle(.secondary)
                .navigationTitle(title)
        }
    }
}

extension String: @retroactive Identifiable {
    public var id: String { self }
}
