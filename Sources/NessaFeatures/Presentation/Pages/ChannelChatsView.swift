import NessaDesignSystem
import SwiftUI

/// One project's workspace: lands directly in the project's coordinator chat, with
/// the project's threads one tap away in the top bar.
struct ChannelChatsView: View {
  var store: MessagesViewModel
  let channel: NessaChannel
  var dictation: DictationViewModel
  /// Hands back a first message whose chat couldn't be made.
  var outgoing: OutgoingMessagesViewModel
  let onOpen: (String) -> Void
  /// Starts a chat in this project with the composer's message; the caller opens it at once.
  let onStart: (HomeFirstMessage) -> Void
  /// Pushes the project's thread list.
  let onShowThreads: () -> Void
  /// The coordinator chat, kept once chosen so new activity in another thread
  /// never swaps the chat out from under the reader.
  @State private var coordinatorID: String?

  var body: some View {
    let allChats = store.conversations(inChannel: channel.id)
    let hasWaiting = allChats.contains { store.waitingPermission(in: $0.id) != nil }
    let coordinator =
      allChats.first { $0.id == coordinatorID } ?? coordinatorConversation(in: allChats)

    Group {
      if let coordinator {
        NessaThreadView(
          store: store,
          outgoing: outgoing,
          conversationID: coordinator.id,
          dictation: dictation,
          autoFocusComposer: false,
          titleOverride: channel.name,
          projectThreads: (count: allChats.count, waiting: hasWaiting, action: onShowThreads)
        )
        .id(coordinator.id)
      } else {
        emptyCoordinatorView
      }
    }
    .onChange(of: coordinator?.id, initial: true) { _, id in
      if coordinatorID == nil, let id { coordinatorID = id }
    }
  }

  /// Picks the project's coordinator conversation: prefers one named after the
  /// project or "Coordinator", otherwise the newest conversation in the project.
  private func coordinatorConversation(in chats: [NessaConversation]) -> NessaConversation? {
    if let named = chats.first(where: {
      let title = store.chatName($0.id)
      return title.caseInsensitiveCompare(channel.name) == .orderedSame
        || title.localizedCaseInsensitiveContains("coordinator")
    }) {
      return named
    }
    return chats.first
  }

  private var emptyCoordinatorView: some View {
    VStack(spacing: NessaSpacing.md) {
      Spacer(minLength: 0)
      NessaIcon(.folder, size: MessagesStyle.homeButton)
        .foregroundStyle(MessagesStyle.secondary)
      Text(channel.name)
        .font(MessagesStyle.greeting)
        .foregroundStyle(MessagesStyle.foreground)
      Text("Start talking with your \(channel.name) coordinator.")
        .font(MessagesStyle.body)
        .foregroundStyle(MessagesStyle.secondary)
        .multilineTextAlignment(.center)
      Spacer(minLength: 0)
    }
    .padding(.horizontal, MessagesStyle.horizontal)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .messagesAmbientGround()
    .messagesBar(edge: .bottom) {
      ProjectComposerBar(
        store: store, channel: channel, dictation: dictation, outgoing: outgoing,
        placeholder: "Message \(channel.name) coordinator", onStart: onStart)
    }
    .navigationTitle(channel.name)
    .nessaInlineNavigationTitle()
    .toolbar {
      BarTitle(channel.name)
      ToolbarItem(placement: .automatic) {
        ProjectThreadsButton(count: 0, waiting: false, action: onShowThreads)
      }
    }
  }

}
