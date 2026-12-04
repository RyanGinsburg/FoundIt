import SwiftUI

struct AccountView: View {
    @Environment(AuthManager.self) private var auth
    @State private var user: User?
    @State private var items: [Item] = []
    @State private var error: String?
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label(user?.name ?? auth.userName, systemImage: "person.circle")
                        .font(.title2)
                    Text(user?.email ?? "")
                }
                Section("My reports") {
                    LabeledContent("Lost", value: String(items.filter { $0.type == "lost" }.count))
                    LabeledContent("Found", value: String(items.filter { $0.type == "found" }.count))
                    LabeledContent("Returned", value: String(items.filter { $0.status == "returned" }.count))
                    ForEach(items) { item in
                        NavigationLink { ReportDetail(item: item) } label: {
                            VStack(alignment: .leading) { Text(item.title); Text(item.status ?? "").font(.caption) }
                        }
                    }
                }
                if let error { Text(error).foregroundStyle(.red) }
                NavigationLink("Claims") { ClaimsView() }
                Button("Log Out", role: .destructive) { auth.logOut() }
            }
            .navigationTitle("Profile")
            .task { await load() }
            .refreshable { await load() }
        }
    }
    private func load() async {
        do {
            user = try await APIClient.shared.me()
            items = try await APIClient.shared.myItems()
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}
