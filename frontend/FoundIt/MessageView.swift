import SwiftUI
import MapKit

/// The Chats tab: one conversation per approved claim.
struct MessageView: View {
    @State private var conversations: [Conversation] = []
    @State private var loaded = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                if let error { Text(error).foregroundStyle(.red) }
                if loaded && conversations.isEmpty && error == nil {
                    Text("No chats yet. A chat opens when a finder approves a claim.")
                        .foregroundStyle(.secondary)
                }
                ForEach(conversations) { conversation in
                    NavigationLink {
                        ChatThread(conversationID: conversation.id,
                                   title: conversation.otherUser.name,
                                   subtitle: conversation.item.title)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(conversation.otherUser.name).font(.headline)
                                Spacer()
                                Text(APITime.short(conversation.lastMessage?.timestamp))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Text(conversation.item.title).font(.subheadline)
                            Text(conversation.lastMessage?.content ?? "No messages yet")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }
            .navigationTitle("Chats")
            .task { await load() }
            .refreshable { await load() }
        }
    }

    private func load() async {
        do {
            conversations = try await APIClient.shared.conversations()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        loaded = true
    }
}

/// One conversation between a finder and an owner.
struct ChatThread: View {
    let conversationID: Int
    let title: String
    var subtitle: String? = nil

    @Environment(AuthManager.self) private var auth
    @State private var messages: [Message] = []
    @State private var draft = ""
    @State private var sending = false
    @State private var error: String?
    @State private var showMap = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 8) {
                        if let subtitle {
                            Text("About: \(subtitle)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.top, 8)
                        }
                        ForEach(messages) { message in
                            MessageBubble(message: message, isMine: message.sender.id == auth.userID)
                                .id(message.id)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 8)
                }
                .onChange(of: messages.last?.id) {
                    if let last = messages.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                }
            }

            if let error {
                Text(error).font(.caption).foregroundStyle(.red).padding(.horizontal)
            }

            HStack(spacing: 10) {
                Button {
                    showMap = true
                } label: {
                    Image(systemName: "mappin.and.ellipse").font(.title3)
                }
                .accessibilityLabel("Pick a meeting spot")

                TextField("Message", text: $draft, axis: .vertical)
                    .lineLimit(1...4)
                    .textFieldStyle(.roundedBorder)

                Button {
                    Task { await send(draft) }
                } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.title2)
                }
                .disabled(sending || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel("Send")
            }
            .tint(Theme.primary)
            .padding()
            .background(.bar)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            // Refresh every 5 seconds while the chat is open (stops when you leave)
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(for: .seconds(5))
            }
        }
        .sheet(isPresented: $showMap) {
            CampusMapView { place in
                Task { await send(CampusMapView.meetingMessage(for: place)) }
            }
        }
    }

    private func load() async {
        do {
            let latest = try await APIClient.shared.messages(conversationID: conversationID)
            if latest != messages { messages = latest }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func send(_ text: String) async {
        let content = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { return }
        sending = true
        defer { sending = false }
        do {
            let message = try await APIClient.shared.sendMessage(conversationID: conversationID, content: content)
            if !messages.contains(where: { $0.id == message.id }) { messages.append(message) }
            if text == draft { draft = "" }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Your messages on the right in blue, theirs on the left in gray.
struct MessageBubble: View {
    let message: Message
    let isMine: Bool

    var body: some View {
        HStack {
            if isMine { Spacer(minLength: 50) }
            VStack(alignment: isMine ? .trailing : .leading, spacing: 2) {
                Text(message.content)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(isMine ? Theme.primary : Color(.secondarySystemBackground),
                                in: RoundedRectangle(cornerRadius: 16))
                    .foregroundStyle(isMine ? .white : .primary)
                Text(APITime.short(message.timestamp))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if !isMine { Spacer(minLength: 50) }
        }
    }
}
