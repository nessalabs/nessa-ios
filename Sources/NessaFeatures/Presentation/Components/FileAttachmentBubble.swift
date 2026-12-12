import NessaDesignSystem
import SwiftUI

/// A file sent in a chat: its name in a tile. Tapping one whose bytes can be had fetches it
/// through the chat's shared loader, one file at a time, and shows it: text in the app's
/// viewer, the rest in Quick Look. One whose bytes never reached the gateway (a linked path)
/// only shows its name.
struct FileAttachmentBubble: View {
  let file: NessaFileAttachment
  /// The message it is, which names it to the loader.
  let id: String
  let conversationID: String
  var store: MessagesViewModel
  /// A static copy for the reaction menu's preview: no button.
  var preview = false
  @Environment(\.filePreviews) private var loader

  var body: some View {
    if !preview, let loader, FilePreviewLoader.canOpen(file) {
      Button {
        loader.open(file, id: id, conversationID: conversationID, from: store)
      } label: {
        tile(opening: loader.opening == id, progress: loader.progress)
      }
      .buttonStyle(.plain)
      .disabled(loader.opening != nil)
      .accessibilityHint("Opens the file")
    } else {
      tile(opening: false, progress: nil)
    }
  }

  private func tile(opening: Bool, progress: Double?) -> some View {
    HStack(spacing: NessaSpacing.xs) {
      Label(file.name, systemImage: "doc").font(MessagesStyle.body)
      if opening { FileOpeningIndicator(progress: progress) }
    }
    .padding(MessagesStyle.bubbleInset)
    .background(
      MessagesStyle.control,
      in: RoundedRectangle(cornerRadius: MessagesStyle.replyPreviewRadius))
  }
}
