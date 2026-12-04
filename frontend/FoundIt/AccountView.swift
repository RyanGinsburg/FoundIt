import SwiftUI

/// The Profile tab: name, email, report counts, and Log Out.
struct AccountView: View {
    @Environment(AuthManager.self) private var auth
    @State private var user: User?
    @State private var error: String?
    @State private var editingName = false
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        Image(systemName: "person.crop.circle.fill")
                            .font(.system(size: 52))
                            .foregroundStyle(Theme.primary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(user?.name ?? auth.userName).font(.title2.bold())
                            if let email = user?.email {
                                Text(email).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    Button("Edit name") {
                        newName = user?.name ?? auth.userName
                        editingName = true
                    }
                }

                Section("My reports") {
                    LabeledContent("Lost", value: count(user?.lostCount))
                    LabeledContent("Found", value: count(user?.foundCount))
                    LabeledContent("Returned or recovered", value: count(user?.returnedCount))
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

    private func count(_ value: Int?) -> String {
        value.map(String.init) ?? "–"
    }

    private func load() async {
        do {
            user = try await APIClient.shared.me()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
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
