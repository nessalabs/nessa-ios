import NessaDesignSystem
import SwiftUI

/// A file sent in a chat: its name in a tile. Tapping one whose bytes can be had fetches it
/// and shows it in Quick Look; one whose bytes never reached the gateway only shows its name.
struct FileAttachmentBubble: View {
  let file: NessaFileAttachment
  let conversationID: String
  var store: MessagesViewModel
  /// A static copy for the reaction menu's preview: no button, no viewer.
  var preview = false
  @State private var loader = FilePreviewLoader()

  var body: some View {
    if preview || !FilePreviewLoader.canOpen(file) {
      tile(opening: false)
    } else {
      Button {
        loader.open(file, id: file.name, conversationID: conversationID, from: store)
      } label: {
        tile(opening: loader.opening != nil)
      }
      .buttonStyle(.plain)
      .disabled(loader.opening != nil)
      .accessibilityHint("Opens the file")
      .filePreview(loader)
    }
  }

  private func tile(opening: Bool) -> some View {
    HStack(spacing: NessaSpacing.xs) {
      Label(file.name, systemImage: "doc").font(MessagesStyle.body)
      if opening { FileOpeningIndicator(progress: loader.progress) }
    }
    .padding(MessagesStyle.bubbleInset)
    .background(
      MessagesStyle.control,
      in: RoundedRectangle(cornerRadius: MessagesStyle.replyPreviewRadius))
  }
}
