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
               
                Section {
                    HStack {
                        VStack(spacing: 6) {
                            Text("\(items.filter { $0.type == "lost" }.count)")
                                .font(.title.bold())
                                .foregroundStyle(Theme.primary)

                            Text("Lost")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)

                        Divider()

                        VStack(spacing: 6) {
                            Text("\(items.filter { $0.type == "found" }.count)")
                                .font(.title.bold())
                                .foregroundStyle(Theme.primary)

                            Text("Found")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)

                        Divider()

                        VStack(spacing: 6) {
                            Text("\(items.filter { $0.status == "returned" }.count)")
                                .font(.title.bold())
                                .foregroundStyle(Theme.primary)

                            Text("Returned")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .padding(.vertical, 12)
                }

                Section {
                    if items.isEmpty {
                        Text("No reports yet.")
                            .foregroundStyle(.secondary)
                    }

                    ForEach(items) { item in
                        NavigationLink {
                            ReportDetail(item: item)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(item.title)
                                        .font(.headline)

                                    Text((item.type ?? "Unknown").capitalized + " Item")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                Text((item.status ?? "").capitalized)
                                    .font(.caption)
                                    .foregroundStyle(Theme.primary)
                            }
                            .padding(.vertical, 8)
                        }
                    }
                } header: {
                    Text("Your Reports")
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .textCase(nil)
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
