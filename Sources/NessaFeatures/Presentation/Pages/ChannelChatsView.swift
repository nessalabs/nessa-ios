import NessaDesignSystem
import SwiftUI

/// One project's workspace: lands directly in the project's coordinator chat (the one the
/// gateway names for it), with the project's threads one tap away in the top bar.
struct ChannelChatsView: View {
  var store: MessagesViewModel
  let channel: NessaChannel
  var gatewayEntry: GatewayEntryKey? = nil
  var dictation: DictationViewModel
  /// Hands back a first message whose chat couldn't be made.
  var outgoing: OutgoingMessagesViewModel
  let onOpen: (String) -> Void
  /// Starts a chat in this project with the composer's message, as the named conversation
  /// when given (the coordinator), and returns its id; it is shown here, in place, so it is
  /// never pushed on top of itself.
  let onStart: (HomeFirstMessage, _ conversationID: String?) -> String
  /// Pushes the project's thread list.
  let onShowThreads: () -> Void
  /// Says which chat the project opened at.
  let onShown: (String) -> Void
  /// Off where the project's places stand in a row above the chat.
  var showsThreadsButton = true
  var work: WorkContext? = nil
  /// The coordinator chat, kept once chosen so new activity in another thread
  /// never swaps the chat out from under the reader.
  @State private var coordinatorID: String?

  var body: some View {
    let allChats = store.conversations(inChannel: channel.id)
    let threads = store.threads(in: channel)
    let hasWaiting = threads.contains { store.waits(in: $0.id) }
    // The gateway's coordinator once it exists; a chat just started here before the
    // project's list has it; a guess only from a gateway that names none.
    let named = channel.coordinator
    let coordinator =
      coordinatorID
      ?? (named.flatMap { id in allChats.contains { $0.id == id } ? id : nil })
      ?? (channel.coordinatorConversationId == nil ? coordinatorConversation(in: allChats)?.id : nil)

    Group {
      if let coordinator {
        NessaThreadView(
          store: store,
          outgoing: outgoing,
          conversationID: coordinator,
          gatewayEntry: gatewayEntry,
          dictation: dictation,
          autoFocusComposer: false,
          titleOverride: channel.name,
          projectThreads: showsThreadsButton
            ? (count: threads.count, waiting: hasWaiting, action: onShowThreads) : nil,
          work: work
        )
        .id(coordinator)
      } else {
        emptyCoordinatorView(threads: threads.count, waiting: hasWaiting)
      }
    }
    .onChange(of: coordinator, initial: true) { _, id in
      if coordinatorID == nil, let id { coordinatorID = id }
      if let id { onShown(id) }
    }
    .nessaTrailingEdgePull(icon: .chats, action: onShowThreads)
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

  private func emptyCoordinatorView(threads: Int, waiting: Bool) -> some View {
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
        store: store, channel: channel, gatewayEntry: gatewayEntry, dictation: dictation,
        outgoing: outgoing,
        placeholder: "Message \(channel.name)",
        onStart: { coordinatorID = onStart($0, channel.coordinator) })
    }
    .screenBar(channel.name)
    .toolbar {
      ToolbarItem(placement: .automatic) {
        if showsThreadsButton {
          ProjectThreadsButton(count: threads, waiting: waiting, action: onShowThreads)
        }
      }
    }
  }

}
