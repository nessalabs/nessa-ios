import NessaDesignSystem
import SwiftUI

/// The bar at the foot of a project screen: the connection pill over a composer whose
/// message starts a new chat in the project. A first message whose chat couldn't be made
/// comes back into it, unless something new is typed.
struct ProjectComposerBar: View {
  var store: MessagesViewModel
  let channel: NessaChannel
  let gatewayEntry: GatewayEntryKey?
  /// Kept from the first one handed in: the navigation destination that builds this bar
  /// makes a fresh model each time it re-renders, which must not cut off a dictation.
  @State private var dictation: DictationViewModel
  var outgoing: OutgoingMessagesViewModel
  let placeholder: String
  /// Starts a chat in this project with the composer's message; the caller opens it at once.
  let onStart: (HomeFirstMessage) -> Void
  @State private var composer = ComposerDraftViewModel()

  init(
    store: MessagesViewModel, channel: NessaChannel, gatewayEntry: GatewayEntryKey? = nil,
    dictation: DictationViewModel,
    outgoing: OutgoingMessagesViewModel, placeholder: String,
    onStart: @escaping (HomeFirstMessage) -> Void
  ) {
    self.store = store
    self.channel = channel
    self.gatewayEntry = gatewayEntry
    _dictation = State(initialValue: dictation)
    self.outgoing = outgoing
    self.placeholder = placeholder
    self.onStart = onStart
  }

  var body: some View {
    VStack(spacing: NessaSpacing.xs) {
      ConnectionStatusBanner(store: store)
      MessageComposer(
        draft: $composer.text, reply: $composer.reply, attachments: $composer.attachments,
        recipient: channel.name, dictation: dictation,
        sending: store.busy, connected: store.connected,
        attachmentPolicy: store.attachmentPolicy,
        submissionAllowed: store.canCreateChat,
        placeholder: placeholder,
        endsEditingOnSend: true,
        onSend: start)
    }
    .padding(.bottom, MessagesStyle.bottomInset)
    .onAppear {
      composer.live(on: store.drafts, as: DraftShelf.newChat(in: channel.channelId))
      takeReturned()
    }
    .onChange(of: outgoing.returned.isEmpty) { _, _ in takeReturned() }
  }

  private func takeReturned() {
    guard composer.text.isEmpty, composer.attachments.isEmpty,
      let first = outgoing.takeReturned(
        channel: channel.channelId, entry: gatewayEntry)
    else { return }
    composer.text = first.text
    composer.attachments = first.attachments
  }

  /// The draft moves to the new chat, which opens at once and shows whether it got through.
  private func start() {
    let first = HomeFirstMessage(text: composer.text, attachments: composer.attachments)
    composer.text = ""
    composer.attachments = []
    onStart(first)
  }
}
