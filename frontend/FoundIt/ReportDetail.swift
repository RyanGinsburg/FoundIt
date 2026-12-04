import SwiftUI

/// One of the user's own reports. Lost reports show their matches;
/// found reports show the claims people made on them.
struct ReportDetail: View {
    @State var item: Item
    @Environment(\.dismiss) private var dismiss
    @State private var matches: [Match] = []
    @State private var claims: [Claim] = []
    @State private var loaded = false
    @State private var error: String?
    @State private var pendingClaim: Match?
    @State private var showEdit = false
    @State private var confirmDelete = false
    @State private var confirmReturn = false
    @State private var busy = false

    var body: some View {
        List {
            Section {
                if let photos = item.photos, !photos.isEmpty {
                    ScrollView(.horizontal) {
                        HStack {
                            ForEach(photos) { photo in
                                AuthImage(path: photo.url)
                                    .frame(width: 220, height: 180)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                }
                HStack {
                    TypeBadge(item: item)
                    Badge(text: item.statusText, color: item.isActive ? Theme.textSecondary : Theme.primary)
                }
                LabeledContent("Category", value: item.category.replacingOccurrences(of: "_", with: " ").capitalized)
                LabeledContent(item.isLost ? "Lost at" : "Found at", value: item.location ?? "")
                LabeledContent("Date", value: item.dateText)
                if let custody = item.custodyText { LabeledContent("Where it is", value: custody) }
                if let description = item.description, !description.isEmpty { Text(description) }
            }

            if let details = item.privateDetails {
                Section {
                    Text(details)
                } header: {
                    Label("Private details", systemImage: "lock.fill")
                } footer: {
                    Text("Only the finder of an item you claim sees these. They can't be edited.")
                }
            }

            if item.isActive {
                Section {
                    Button {
                        confirmReturn = true
                    } label: {
                        Label(item.isLost ? "I got it back" : "Mark as returned to owner",
                              systemImage: "checkmark.circle.fill")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(busy)
                    .buttonRow()
                } footer: {
                    Text(item.isLost
                         ? "Closes this report and stops new matches."
                         : "Use this once the owner has their item. Anyone with an open claim is notified.")
                }
            }

            if item.isLost { matchesSection } else { claimsSection }

            if let error { Text(error).foregroundStyle(.red) }
        }
        .navigationTitle(item.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if item.isActive {
                        Button { showEdit = true } label: { Label("Edit", systemImage: "pencil") }
                    }
                    Button(role: .destructive) { confirmDelete = true } label: { Label("Delete", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .disabled(busy)
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $showEdit) {
            EditReportView(item: item) { Task { await load() } }
        }
        .confirmationDialog(item.isLost ? "Mark this item as recovered?" : "Mark this item as returned?",
                            isPresented: $confirmReturn, titleVisibility: .visible) {
            Button(item.isLost ? "Yes, I got it back" : "Yes, it's returned") { Task { await markReturned() } }
        } message: {
            Text("This can't be undone.")
        }
        .confirmationDialog("Delete this report?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { Task { await delete() } }
        } message: {
            Text(item.isLost
                 ? "Its matches are removed. Claims you already made stay open."
                 : "Its photos, claims, and chats are deleted too. This can't be undone.")
        }
        .alert("Submit ownership claim?",
               isPresented: Binding(get: { pendingClaim != nil }, set: { if !$0 { pendingClaim = nil } }),
               presenting: pendingClaim) { match in
            Button("Submit") { Task { await claim(match) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Your locked private details will be sent to the finder. You can only claim an item once.")
        }
    }

    // MARK: - Sections

    private var matchesSection: some View {
        Section("Possible matches") {
            if loaded && matches.isEmpty {
                Text(item.isActive ? "No matches yet. We'll notify you when one comes in." : "No matches.")
                    .foregroundStyle(.secondary)
            }
            ForEach(matches) { match in
                VStack(alignment: .leading, spacing: 6) {
                    Text(match.foundItem.title).font(.headline)
                    Text("\(match.foundItem.location ?? "") • \(match.foundItem.dateText)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if let claimID = match.claimId {
                        NavigationLink {
                            ClaimLoader(claimID: claimID)
                        } label: {
                            Label("Claimed. View your claim", systemImage: "checkmark.seal")
                        }
                    } else {
                        Label("Photo and description unlock after you claim", systemImage: "lock")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if item.isActive {
                            Button("This might be mine") { pendingClaim = match }
                                .buttonStyle(PrimaryButtonStyle(fullWidth: false))
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private var claimsSection: some View {
        Section("Claims on this item") {
            if loaded && claims.isEmpty {
                Text("No claims yet.").foregroundStyle(.secondary)
            }
            ForEach(claims) { claim in
                NavigationLink {
                    ClaimDetail(claim: claim, received: true)
                } label: {
                    HStack {
                        Text(claim.claimant?.name ?? "Claimant")
                        Spacer()
                        Text(claim.statusText(asFinder: true))
                            .font(.caption)
                            .foregroundStyle(claim.statusColor)
                    }
                }
            }
        }
    }

    // MARK: - Actions

    private func load() async {
        do {
            item = try await APIClient.shared.getItem(id: item.id)
            if item.isLost {
                matches = try await APIClient.shared.matches(lostItemID: item.id)
            } else {
                claims = try await APIClient.shared.itemClaims(itemID: item.id)
            }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        loaded = true
    }

    private func claim(_ match: Match) async {
        do {
            _ = try await APIClient.shared.claim(matchID: match.id)
            await load()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func markReturned() async {
        busy = true
        defer { busy = false }
        do {
            item = try await APIClient.shared.markReturned(id: item.id)
            await load()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func delete() async {
        busy = true
        defer { busy = false }
        do {
            try await APIClient.shared.deleteItem(id: item.id)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Opens a report by id (from a notification).
struct ReportLoader: View {
    let itemID: Int
    @State private var item: Item?
    @State private var error: String?

    var body: some View {
        Group {
            if let item {
                ReportDetail(item: item)
            } else if let error {
                Text(error).foregroundStyle(.red).padding()
            } else {
                ProgressView()
            }
        }
        .task {
            do { item = try await APIClient.shared.getItem(id: itemID) }
            catch { self.error = error.localizedDescription }
        }
    }
}
