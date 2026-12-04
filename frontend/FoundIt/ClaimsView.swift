import SwiftUI

/// The Claims tab: claims I made, and claims other people made on items I found.
struct ClaimsView: View {
    @State private var submitted: [Claim] = []
    @State private var received: [Claim] = []
    @State private var loaded = false
    @State private var error: String?

    var body: some View {
        List {
            if let error { Text(error).foregroundStyle(.red) }
            Section("Claims on items I found") {
                if loaded && received.isEmpty {
                    Text("No one has claimed your found items yet.").foregroundStyle(.secondary)
                }
                ForEach(received) { claim in
                    NavigationLink { ClaimDetail(claim: claim, received: true) } label: { row(claim, asFinder: true) }
                }
            }
            Section("Claims I made") {
                if loaded && submitted.isEmpty {
                    Text("Tap \"This might be mine\" on a match to make a claim.").foregroundStyle(.secondary)
                }
                ForEach(submitted) { claim in
                    NavigationLink { ClaimDetail(claim: claim, received: false) } label: { row(claim, asFinder: false) }
                }
            }
        }
        .navigationTitle("Claims")
        .task { await load() }
        .refreshable { await load() }
    }

    private func row(_ claim: Claim, asFinder: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(claim.item.title).font(.headline)
            if asFinder, let name = claim.claimant?.name {
                Text("From \(name)").font(.subheadline).foregroundStyle(.secondary)
            }
            Text(claim.statusText(asFinder: asFinder))
                .font(.caption.weight(.semibold))
                .foregroundStyle(claim.statusColor)
        }
    }

    private func load() async {
        do {
            async let mine = APIClient.shared.submittedClaims()
            async let theirs = APIClient.shared.receivedClaims()
            (submitted, received) = try await (mine, theirs)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        loaded = true
    }
}

/// One claim. `received` is true when I'm the finder looking at someone's claim.
struct ClaimDetail: View {
    @State var claim: Claim
    let received: Bool

    @State private var error: String?
    @State private var busy = false
    @State private var confirmDecline = false
    @State private var confirmWithdraw = false

    var body: some View {
        List {
            Section {
                LabeledContent("Status") {
                    Text(claim.statusText(asFinder: received))
                        .foregroundStyle(claim.statusColor)
                        .fontWeight(.semibold)
                }
                if let conversationID = claim.conversationId {
                    NavigationLink {
                        ChatThread(conversationID: conversationID,
                                   title: received ? (claim.claimant?.name ?? "Owner") : "Finder",
                                   subtitle: claim.item.title)
                    } label: {
                        Label(received ? "Message the owner" : "Message the finder", systemImage: "message.fill")
                            .foregroundStyle(Theme.primary)
                    }
                }
            }

            itemSection
            ownershipSection
            pickupSection
            actionsSection

            if let error { Text(error).foregroundStyle(.red) }
        }
        .navigationTitle("Claim")
        .navigationBarTitleDisplayMode(.inline)
        .task { await reload() }
        .refreshable { await reload() }
        .confirmationDialog("Decline this claim?", isPresented: $confirmDecline, titleVisibility: .visible) {
            Button("Decline", role: .destructive) { Task { await review(false) } }
        } message: {
            Text("They won't be able to claim this item again.")
        }
        .confirmationDialog("Withdraw your claim?", isPresented: $confirmWithdraw, titleVisibility: .visible) {
            Button("Withdraw", role: .destructive) { Task { await withdraw() } }
        } message: {
            Text("You can't claim this item again after withdrawing.")
        }
    }

    // MARK: - Sections

    private var itemSection: some View {
        Section("Item") {
            Text(claim.item.title).font(.headline)
            if let photos = claim.item.photos, !photos.isEmpty {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(photos) { photo in
                            AuthImage(path: photo.url)
                                .frame(width: 220, height: 180)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                    }
                }
            }
            if let description = claim.item.description, !description.isEmpty { Text(description) }
            if let location = claim.item.location { LabeledContent("Found at", value: location) }
        }
    }

    @ViewBuilder
    private var ownershipSection: some View {
        if let details = claim.ownershipDetails {
            Section {
                if received, let name = claim.claimant?.name {
                    LabeledContent("Claimed by", value: name)
                }
                Text(details)
                    .font(.title3.weight(.semibold))
                    .padding(.vertical, 4)
                if let reported = APITime.date(claim.lostReportSubmittedAt) {
                    LabeledContent("Lost report filed",
                                   value: reported.formatted(date: .abbreviated, time: .shortened))
                }
            } header: {
                Label(received ? "Their private details" : "Your private details", systemImage: "lock.fill")
            } footer: {
                Text(received
                     ? "Compare these with the item. They were written before the owner could see your photos or description."
                     : "Locked when you made the claim. The finder compares them with the item.")
            }
        } else if received, let name = claim.claimant?.name {
            Section("Claimed by") { Text(name) }
        }
    }

    @ViewBuilder
    private var pickupSection: some View {
        if let pickup = claim.pickup, claim.status != "withdrawn", claim.status != "declined" {
            Section("Pickup") {
                Text(pickup.instructions)
                if pickup.custodyType == "desk" {
                    LabeledContent("Reference code") {
                        Text(pickup.referenceCode)
                            .font(.title2.monospaced().weight(.bold))
                    }
                }
            }
        } else if received && claim.status == "self_pickup" {
            Section("Pickup") {
                Text("The owner will pick it up. No review is needed for items at a desk or left where they were found.")
            }
        }
    }

    @ViewBuilder
    private var actionsSection: some View {
        if received && claim.status == "pending" {
            Section {
                Button {
                    Task { await review(true) }
                } label: {
                    Label("Approve: it's theirs", systemImage: "checkmark.circle.fill")
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(busy)
                .buttonRow()
                Button {
                    confirmDecline = true
                } label: {
                    Label("Decline", systemImage: "xmark.circle").foregroundStyle(.red)
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(busy)
                .buttonRow()
            } footer: {
                Text("Approving opens a chat so you can arrange a pickup.")
            }
        }
        if !received && ["pending", "self_pickup"].contains(claim.status) {
            Section {
                Button {
                    confirmWithdraw = true
                } label: {
                    Text("Withdraw claim").foregroundStyle(.red)
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(busy)
                .buttonRow()
            }
        }
    }

    // MARK: - Actions

    private func reload() async {
        do {
            claim = try await APIClient.shared.getClaim(id: claim.id)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func review(_ approve: Bool) async {
        busy = true
        defer { busy = false }
        do {
            claim = try await APIClient.shared.reviewClaim(id: claim.id, approve: approve)
            error = nil
            NotificationCenter.default.post(name: .badgesChanged, object: nil)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func withdraw() async {
        busy = true
        defer { busy = false }
        do {
            claim = try await APIClient.shared.withdrawClaim(id: claim.id)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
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
