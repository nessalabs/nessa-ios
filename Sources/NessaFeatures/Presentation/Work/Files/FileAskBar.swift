import NessaDesignSystem
import SwiftUI

/// The message box under an open file: what is asked starts a chat in the file's project, with
/// the file and the picked lines named before it, and the chat opens.
struct FileAskBar: View {
  let context: WorkContext
  let project: String
  let path: String
  let model: FileModel
  @State private var dictation: DictationViewModel
  @Bindable var composer: ComposerDraftViewModel

  init(
    context: WorkContext, project: String, path: String, model: FileModel,
    composer: ComposerDraftViewModel
  ) {
    self.context = context
    self.project = project
    self.path = path
    self.model = model
    self.composer = composer
    _dictation = State(initialValue: context.makeDictation())
  }

  var body: some View {
    MessageComposer(
      draft: $composer.text, reply: $composer.reply, attachments: $composer.attachments,
      recipient: "a new chat", dictation: dictation, sending: context.store.busy,
      connected: context.store.connected, attachmentPolicy: context.store.attachmentPolicy,
      submissionAllowed: context.store.canCreateChat,
      placeholder: "Ask about \(model.choice.name ?? "this file")", endsEditingOnSend: true,
      onSend: send)
  }

  private func send() {
    let first = HomeFirstMessage(
      text: FileQuestion.text(
        composer.text, path: path, choice: model.choice, lines: model.code?.lines ?? []),
      attachments: composer.attachments)
    composer.text = ""
    composer.attachments = []
    model.choice.clear()
    context.openChat(
      context.outgoing.start(first, channel: project, entry: context.entry, store: context.store))
  }
}
