import SwiftUI
import MapKit

/// The Chats tab: one conversation per approved claim.
struct MessageView: View {
    @State private var conversations: [Conversation] = []
    /// Chats with an unread new_message notification.
    @State private var unreadChatIDs: Set<Int> = []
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
                                if unreadChatIDs.contains(conversation.id) {
                                    Circle().fill(Theme.primary).frame(width: 9, height: 9)
                                        .accessibilityLabel("Unread")
                                }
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
            if let unread = try? await APIClient.shared.notifications(unreadOnly: true) {
                unreadChatIDs = Set(unread.filter { $0.type == "new_message" }.compactMap(\.conversationId))
            }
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

    private var canSend: Bool {
        !sending && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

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
                    Image(systemName: "mappin.and.ellipse")
                        .font(.title3)
                        .foregroundStyle(Theme.primary)
                        .frame(width: 40, height: 40)
                        .background(Theme.control, in: Circle())
                }
                .accessibilityLabel("Pick a meeting spot")

                TextField("", text: $draft, prompt: Text("Message").foregroundStyle(Theme.textSecondary), axis: .vertical)
                    .lineLimit(1...4)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Theme.control, in: RoundedRectangle(cornerRadius: 20))

                Button {
                    Task { await send(draft) }
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(canSend ? Theme.onPrimary : Theme.textSecondary)
                        .frame(width: 40, height: 40)
                        .background(canSend ? Theme.primary : Theme.control, in: Circle())
                }
                .disabled(!canSend)
                .accessibilityLabel("Send")
            }
            .padding(.horizontal)
            .padding(.vertical, 10)
            .background(Theme.background)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            // Refresh every 5 seconds while the chat is open (stops when you leave)
            while !Task.isCancelled {
                await load()
                await markChatRead()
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

    /// Clears this chat's unread-message notification so the Chats badge goes away.
    private func markChatRead() async {
        guard let unread = try? await APIClient.shared.notifications(unreadOnly: true) else { return }
        let mine = unread.filter { $0.type == "new_message" && $0.conversationId == conversationID }
        guard !mine.isEmpty else { return }
        for notification in mine {
            try? await APIClient.shared.markNotificationRead(id: notification.id)
        }
        NotificationCenter.default.post(name: .badgesChanged, object: nil)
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
                    .background(isMine ? Theme.primary : Color(hex: 0x2C2C2E),
                                in: RoundedRectangle(cornerRadius: 18))
                    .foregroundStyle(isMine ? Theme.onPrimary : Color.white)
                Text(APITime.short(message.timestamp))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if !isMine { Spacer(minLength: 50) }
        }
    }
}
