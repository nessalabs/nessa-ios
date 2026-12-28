import NessaDesignSystem
import SwiftUI

/// The field at an opened thing's foot that asks the chat it came from about it. What is typed
/// goes to that chat with `lead` before it, which says what it is about, and the chat opens.
struct WorkAskBar: View {
  let context: WorkContext
  let chat: String
  let placeholder: String
  let lead: String
  @State private var dictation: DictationViewModel
  @State private var composer = ComposerDraftViewModel()

  init(context: WorkContext, chat: String, placeholder: String, lead: String) {
    self.context = context
    self.chat = chat
    self.placeholder = placeholder
    self.lead = lead
    _dictation = State(initialValue: context.makeDictation())
  }

  var body: some View {
    MessageComposer(
      draft: $composer.text, reply: $composer.reply, attachments: $composer.attachments,
      recipient: context.store.chatName(chat), dictation: dictation,
      sending: context.outgoing.isSending(in: chat, entry: context.entry),
      connected: context.store.connected,
      attachmentPolicy: context.store.attachmentPolicy,
      submissionAllowed: context.store.canSubmit(in: chat),
      placeholder: placeholder, endsEditingOnSend: true, onSend: send)
  }

  private func send() {
    context.outgoing.send(
      Self.message(composer.text, about: lead), attachments: composer.attachments, reply: nil,
      to: chat, entry: context.entry, store: context.store)
    composer.text = ""
    composer.attachments = []
    context.openChat(chat)
  }

  nonisolated static func message(_ text: String, about lead: String) -> String {
    let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return words.isEmpty ? lead : lead + "\n\n" + words
  }
}
