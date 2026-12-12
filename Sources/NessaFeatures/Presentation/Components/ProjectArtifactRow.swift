import NessaDesignSystem
import SwiftUI

/// One artifact in a project's list: its kind's glyph in a rounded tile, its title, what it is
/// and the chat it came from, and how long ago that chat changed.
struct ProjectArtifactRow: View {
  let artifact: ProjectArtifact
  /// Its picture is being fetched to open.
  var opening = false

  var body: some View {
    HStack(spacing: 0) {
      Image(systemName: artifact.kind.symbol)
        .font(ArtifactsStyle.tileGlyph)
        .foregroundStyle(MessagesStyle.secondary)
        .frame(width: ArtifactsStyle.tile, height: ArtifactsStyle.tile)
        .background(
          MessagesStyle.control,
          in: RoundedRectangle(cornerRadius: ArtifactsStyle.tileRadius, style: .continuous)
        )
        .frame(width: ArtifactsStyle.tileSlot, alignment: .leading)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
        Text(artifact.title)
          .font(ArtifactsStyle.title)
          .foregroundStyle(MessagesStyle.foreground)
          .lineLimit(1)
          .truncationMode(.middle)
        Text("\(artifact.kind.title) · \(artifact.chatTitle)")
          .font(ArtifactsStyle.detail)
          .foregroundStyle(MessagesStyle.secondary)
          .lineLimit(1)
      }
      Spacer(minLength: NessaSpacing.xs)
      if opening {
        ProgressView().tint(MessagesStyle.secondary)
          .accessibilityLabel("Opening")
      } else {
        Text(RelativeAge.short(sinceMs: artifact.updatedAtMs))
          .font(ArtifactsStyle.detail)
          .foregroundStyle(MessagesStyle.secondary)
          .fixedSize()
      }
    }
    .frame(minHeight: ArtifactsStyle.rowHeight)
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
  }
}

extension ArtifactKind {
  /// The glyph a row's tile shows for the kind.
  var symbol: String {
    switch self {
    case .image: "photo"
    case .document: "doc.text"
    case .code: "chevron.left.forwardslash.chevron.right"
    case .data: "tablecells"
    case .file: "doc"
    }
  }
}
