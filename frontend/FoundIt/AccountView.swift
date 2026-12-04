import SwiftUI

/// The Profile tab: name, email, report counts, your reports, and Log Out.
struct AccountView: View {
    @Environment(AuthManager.self) private var auth
    @State private var user: User?
    @State private var items: [Item] = []
    @State private var loaded = false
    @State private var error: String?
    @State private var editingName = false
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label(user?.name ?? auth.userName, systemImage: "person.circle")
                        .font(.title2)
                    Text(user?.email ?? "")
                    Button("Edit name") {
                        newName = user?.name ?? auth.userName
                        editingName = true
                    }
                }

                Section {
                    HStack {
                        stat(user?.lostCount, "Lost")
                        Divider()
                        stat(user?.foundCount, "Found")
                        Divider()
                        stat(user?.returnedCount, "Returned")
                    }
                    .padding(.vertical, 12)
                }

                Section {
                    if loaded && items.isEmpty {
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

                                    Text("\(item.typeText) Item")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                Text(item.statusText)
                                    .font(.caption)
                                    .foregroundStyle(item.isActive ? Theme.primary : .green)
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

                Section {
                    Button("Log Out", role: .destructive) { auth.logOut() }
                }
            }
            .navigationTitle("Profile")
            .task { await load() }
            .refreshable { await load() }
            .alert("Your name", isPresented: $editingName) {
                TextField("Name", text: $newName)
                Button("Save") { Task { await saveName() } }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    /// One of the three big numbers at the top.
    private func stat(_ value: Int?, _ label: String) -> some View {
        VStack(spacing: 6) {
            Text(value.map(String.init) ?? "–")
                .font(.title.bold())
                .foregroundStyle(Theme.primary)

            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func load() async {
        do {
            user = try await APIClient.shared.me()
            items = try await APIClient.shared.myItems()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        loaded = true
    }

    private func saveName() async {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != user?.name else { return }
        do {
            let updated = try await APIClient.shared.updateName(name)
            user = updated
            auth.updateUser(updated)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}
