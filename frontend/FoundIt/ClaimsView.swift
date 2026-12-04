import SwiftUI

struct ClaimsView: View {
    @State private var submitted: [Claim] = []
    @State private var received: [Claim] = []
    @State private var error: String?
    var body: some View {
        List {
            Section("My claims") {
                if submitted.isEmpty { Text("No submitted claims") }
                ForEach(submitted) { claim in NavigationLink { ClaimDetail(claim: claim, received: false) } label: { row(claim) } }
            }
            Section("Claims on my found items") {
                if received.isEmpty { Text("No received claims") }
                ForEach(received) { claim in NavigationLink { ClaimDetail(claim: claim, received: true) } label: { row(claim) } }
            }
            if let error { Text(error).foregroundStyle(.red) }
        }.navigationTitle("Claims").task { await load() }.refreshable { await load() }
    }
    private func row(_ claim: Claim) -> some View {
        VStack(alignment: .leading) { Text(claim.item.title); Text(claim.status).font(.caption) }
    }
    private func load() async {
        do { submitted = try await APIClient.shared.submittedClaims(); received = try await APIClient.shared.receivedClaims(); error = nil }
        catch { self.error = error.localizedDescription }
    }
}

struct ClaimDetail: View {
    @State var claim: Claim
    let received: Bool
    @State private var error: String?
    @State private var busy = false
    var body: some View {
        List {
            Section("Item") {
                Text(claim.item.title)
                Text(claim.item.description ?? "")
                ForEach(claim.item.photos ?? []) { photo in AuthImage(path: photo.url).frame(height: 180).clipped() }
            }
            Section("Ownership") {
                if let name = claim.claimant?.name { Text(name) }
                Text(claim.ownershipDetails ?? "").font(.headline)
                LabeledContent("Status", value: claim.status)
                if let pickup = claim.pickup { Text(pickup.instructions); Text(pickup.referenceCode) }
            }
            if received && claim.status == "pending" {
                Button("Approve") { Task { await review(true) } }.disabled(busy)
                Button("Decline", role: .destructive) { Task { await review(false) } }.disabled(busy)
            }
            if claim.conversationId != nil { Text("Open the Chats tab to message the other user.") }
            if let error { Text(error).foregroundStyle(.red) }
        }.navigationTitle("Claim")
        .task { do { claim = try await APIClient.shared.request("GET", "/api/claims/\(claim.id)/") } catch { self.error = error.localizedDescription } }
    }
    private func review(_ approve: Bool) async {
        busy = true
        defer { busy = false }
        do { claim = try await APIClient.shared.reviewClaim(id: claim.id, approve: approve); error = nil }
        catch { self.error = error.localizedDescription }
    }
}

/// Opens a claim by id (from a match or a notification).
struct ClaimLoader: View {
    let claimID: Int
    @State private var claim: Claim?
    @State private var error: String?

    var body: some View {
        Group {
            if let claim {
                // claimant is only set on the finder's view of a claim
                ClaimDetail(claim: claim, received: claim.claimant != nil)
            } else if let error {
                Text(error).foregroundStyle(.red).padding()
            } else {
                ProgressView()
            }
        }
        .task {
            do { claim = try await APIClient.shared.getClaim(id: claimID) }
            catch { self.error = error.localizedDescription }
        }
    }
}
