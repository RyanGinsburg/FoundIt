import SwiftUI

struct MessageView: View {
    @State private var conversations: [Conversation] = []
    @State private var error: String?
    var body: some View {
        NavigationStack {
            List {
                if let error { Text(error).foregroundStyle(.red) }
                if conversations.isEmpty && error == nil { Text("No chats yet. Chats open after a claim is approved.") }
                ForEach(conversations) { conversation in
                    NavigationLink {
                        FoundItChatThread(conversation: conversation)
                    } label: {
                        VStack(alignment: .leading) {
                            Text(conversation.otherUser.name).font(.headline)
                            Text(conversation.item.title)
                            Text(conversation.lastMessage?.content ?? "").foregroundStyle(.secondary)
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
        do { conversations = try await APIClient.shared.conversations(); error = nil }
        catch { self.error = error.localizedDescription }
    }
}

struct FoundItChatThread: View {
    let conversation: Conversation
    @State private var messages: [Message] = []
    @State private var draft = ""
    @State private var error: String?
    var body: some View {
        VStack {
            List(messages) { message in
                VStack(alignment: .leading) {
                    Text(message.sender.name).font(.caption)
                    Text(message.content)
                }
            }
            .refreshable { await load() }
            if let error { Text(error).foregroundStyle(.red) }
            HStack {
                TextField("Message", text: $draft).textFieldStyle(.roundedBorder)
                Button("Send") { Task { await send() } }
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }.padding()
        }
        .navigationTitle(conversation.otherUser.name)
        .task { await load() }
    }
    private func load() async {
        do { messages = try await APIClient.shared.messages(conversationID: conversation.id); error = nil }
        catch { self.error = error.localizedDescription }
    }
    private func send() async {
        do {
            let message = try await APIClient.shared.sendMessage(conversationID: conversation.id, content: draft)
            messages.append(message)
            draft = ""
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}
