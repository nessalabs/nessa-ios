import NessaDesignSystem
import SwiftUI

/// A file in a chat or waiting to be sent: what it is, its name and its size. While it is being
/// fetched the spinner takes the sheet's place, so the card keeps its width.
struct FileCard: View {
  let name: String
  let mediaType: String
  var size: Int?
  var opening = false
  var progress: Double?
  /// Room kept free at the end, for a button in the card's corner.
  var trailing: CGFloat = 0
  @ScaledMetric(relativeTo: .subheadline) private var scale: CGFloat = 1

  var body: some View {
    HStack(spacing: MessagesStyle.fileGlyphGap) {
      NessaFileGlyph(
        ArtifactCopy.glyph(.init(fileName: name, mediaType: mediaType)),
        size: MessagesStyle.fileGlyph * min(scale, 1.5)
      )
      .opacity(opening ? 0 : 1)
      .overlay { if opening { ProgressView().tint(MessagesStyle.secondary) } }
      VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
        Text(name)
          .font(MessagesStyle.fileName)
          .foregroundStyle(MessagesStyle.foreground)
          .lineLimit(1)
          .truncationMode(.middle)
        if let detail {
          Text(detail)
            .font(MessagesStyle.fileDetail)
            .foregroundStyle(MessagesStyle.secondary)
            .monospacedDigit()
            .lineLimit(1)
        }
      }
    }
    .padding(.vertical, NessaSpacing.sm)
    .padding(.leading, NessaSpacing.sm)
    .padding(.trailing, MessagesStyle.bubbleInset + trailing)
    .background(
      MessagesStyle.control,
      in: RoundedRectangle(cornerRadius: MessagesStyle.replyPreviewRadius, style: .continuous))
    .frame(maxWidth: MessagesStyle.fileCardWidth * max(scale, 1), alignment: .trailing)
    .fixedSize(horizontal: false, vertical: true)
    .accessibilityElement(children: .combine)
    .accessibilityValue(opening ? "Opening" : "")
  }

  private var detail: String? {
    if opening, let progress {
      return progress.formatted(.percent.precision(.fractionLength(0)))
    }
    return size.map { $0.formatted(.byteCount(style: .file)) }
  }
}
