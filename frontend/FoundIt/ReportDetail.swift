import SwiftUI

struct ReportDetail: View {
    let item: Item
    @State private var matches: [Match] = []
    @State private var claims: [Claim] = []
    @State private var error: String?
    @State private var pending: Match?
    var body: some View {
        List {
            Section("Report") {
                Text(item.title).font(.headline)
                Text(item.location ?? "")
                Text(item.itemDate ?? "")
                Text(item.description ?? "")
                if let details = item.privateDetails { LabeledContent("Private details", value: details) }
                ForEach(item.photos ?? []) { photo in AuthImage(path: photo.url).frame(height: 160).clipped() }
            }
            if item.type == "lost" {
                Section("Possible matches") {
                    if matches.isEmpty { Text("No matches yet") }
                    ForEach(matches) { match in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(match.foundItem.title).font(.headline)
                            Text(match.foundItem.category)
                            Text(match.foundItem.location ?? "")
                            Text(match.foundItem.itemDate ?? "")
                            Label("Photo locked until claim", systemImage: "lock")
                            if match.claimId == nil {
                                Button("This might be mine") { pending = match }.buttonStyle(.borderless)
                            } else { Text("Claim submitted — see Claims") }
                        }
                    }
                }
            } else {
                Section("Received claims") {
                    if claims.isEmpty { Text("No claims yet") }
                    ForEach(claims) { claim in NavigationLink { ClaimDetail(claim: claim, received: true) } label: { Text(claim.claimant?.name ?? "Claimant") } }
                }
            }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .navigationTitle(item.title)
        .task { await load() }
        .refreshable { await load() }
        .alert("Submit ownership claim?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), presenting: pending) { match in
            Button("Submit") { Task { do { _ = try await APIClient.shared.claim(matchID: match.id); await load() } catch { self.error = error.localizedDescription } } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text("Your locked private details will be sent to the finder.") }
    }
    private func load() async {
        do {
            if item.type == "lost" { matches = try await APIClient.shared.matches(lostItemID: item.id) }
            else { claims = try await APIClient.shared.receivedClaims().filter { $0.item.id == item.id } }
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}
