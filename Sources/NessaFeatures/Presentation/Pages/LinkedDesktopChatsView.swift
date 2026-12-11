import NessaDesignSystem
import SwiftUI

/// The chats the linked Mac shares with this phone, read-only. The list is
/// read again from the Mac each time it opens; what was read stays in this
/// pairing's private native cache, which the Mac's revoke withdraws.
struct LinkedDesktopChatsView: View {
  let desktopID: UUID
  var store: DesktopLinkViewModel
  let onOpen: (String) -> Void

  var body: some View {
    let title = store.linkedDesktops.first { $0.id == desktopID }?.name ?? "Your Mac"
    let ours = store.loadedChatsDesktop == desktopID
    let chats = ours ? store.chats : []
    let chatsError = ours ? store.chatsError : nil
    List {
      Group {
        if let error = chatsError {
          Text(error)
            .font(MessagesStyle.caption)
            .foregroundStyle(MessagesStyle.danger)
            .padding(NessaSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .nessaCard()
            .padding(.vertical, NessaSpacing.xs)
        }
        if store.chatsLoading(for: desktopID) && chats.isEmpty {
          HStack(spacing: NessaSpacing.sm) {
            ProgressView()
            Text("Loading shared chats…")
              .font(MessagesStyle.body)
              .foregroundStyle(MessagesStyle.secondary)
          }
          .frame(maxWidth: .infinity)
          .padding(.vertical, NessaSpacing.xl)
        } else if chats.isEmpty, chatsError == nil {
          VStack(spacing: NessaSpacing.xs) {
            Text("No shared chats yet")
              .font(MessagesStyle.title)
              .foregroundStyle(MessagesStyle.foreground)
            Text("On your Mac, share a chat with this phone from its Share menu.")
              .font(MessagesStyle.body)
              .foregroundStyle(MessagesStyle.secondary)
              .multilineTextAlignment(.center)
          }
          .frame(maxWidth: .infinity)
          .padding(.vertical, NessaSpacing.xl)
        }
        ForEach(chats) { conversation in
          Button { onOpen(conversation.id) } label: {
            ConversationRow(conversation: conversation, agentName: "Nessa")
              .contentShape(Rectangle())
          }
          .buttonStyle(.nessaPress)
        }
      }
      .listRowInsets(
        EdgeInsets(
          top: 0, leading: MessagesStyle.horizontal, bottom: 0, trailing: MessagesStyle.horizontal)
      )
      .listRowSeparator(.hidden)
      .listRowBackground(Color.clear)
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    .environment(\.defaultMinListRowHeight, 0)
    .messagesScrollEdges()
    .messagesAmbientGround()
    .navigationTitle(title)
    .nessaInlineNavigationTitle()
    .toolbar { BarTitle(title) }
    .refreshable { await store.refreshChats(for: desktopID) }
    .task(id: desktopID) { await store.refreshChats(for: desktopID) }
    .foregroundStyle(MessagesStyle.foreground)
  }
}

/// One shared chat, read-only: the person's messages and Nessa's replies.
struct LinkedDesktopThreadView: View {
  let desktopID: UUID
  var store: DesktopLinkViewModel
  let conversationID: String
  @State private var view: NessaConversationView?
  @State private var loading = true
  @State private var failed = false

  var body: some View {
    let title = store.chats.first(where: { $0.id == conversationID })?.title ?? "Chat"
    ScrollView {
      LazyVStack(spacing: NessaSpacing.xs) {
        if let view {
          ForEach(view.messages) { turn in
            if !turn.userText.isEmpty {
              MessageBubble(text: turn.userText, outgoing: true)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            ForEach(turn.displayBubbles) { fragment in
              MessageBubble(text: fragment.text, outgoing: false)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
          }
        } else if loading {
          HStack(spacing: NessaSpacing.sm) {
            ProgressView()
            Text("Loading chat…")
              .font(MessagesStyle.body)
              .foregroundStyle(MessagesStyle.secondary)
          }
          .frame(maxWidth: .infinity)
          .padding(.vertical, NessaSpacing.xl)
        } else if failed {
          Text("This chat couldn't be read from your Mac.")
            .font(MessagesStyle.caption)
            .foregroundStyle(MessagesStyle.danger)
            .padding(NessaSpacing.md)
            .frame(maxWidth: .infinity)
            .nessaCard()
        }
      }
      .padding(.horizontal, MessagesStyle.horizontal)
      .padding(.vertical, NessaSpacing.md)
    }
    .defaultScrollAnchor(.bottom)
    .messagesScrollEdges()
    .messagesAmbientGround()
    .foregroundStyle(MessagesStyle.foreground)
    .navigationTitle(title)
    .nessaInlineNavigationTitle()
    .toolbar { BarTitle(title) }
    .task {
      loading = true
      failed = false
      do {
        view = try await store.transcript(conversationID, for: desktopID)
      } catch {
        failed = true
      }
      loading = false
    }
  }
}
