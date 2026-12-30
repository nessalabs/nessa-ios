import NessaDesignSystem
import SwiftUI

/// The half-filled circle, in the secondary colour, that marks something waiting on the person.
struct WaitingMark: View {
  var body: some View {
    Image(systemName: "circle.lefthalf.filled")
      .font(MessagesStyle.smallIcon)
      .foregroundStyle(MessagesStyle.secondary)
      .accessibilityHidden(true)
  }
}

/// A decision's kind ("Command", "Architecture", …) as a small capsule.
struct DecisionCategoryPill: View {
  let toolName: String
  /// Accent-tinted when the card is about the decision itself; muted in a list.
  var emphasized = true

  var body: some View {
    Text(Self.label(for: toolName))
      .font(MessagesStyle.caption)
      .lineLimit(1)
      .fixedSize()
      .foregroundStyle(emphasized ? NessaColor.accentInk : MessagesStyle.secondary)
      .padding(.horizontal, NessaSpacing.xs)
      .padding(.vertical, NessaSpacing.xxs)
      .background(
        emphasized ? NessaDocumentStyle.categoryWash : NessaColor.muted, in: Capsule())
  }

  static func label(for toolName: String) -> String {
    switch toolName.lowercased() {
    case "shell", "bash": "Command"
    case "": "Details"
    case "architecture": "Architecture"
    case "migration": "Migration"
    case "security": "Security"
    default: toolName.capitalized
    }
  }
}

/// One line of dot-separated metadata led by the waiting mark, with the
/// decision's category pinned trailing. Text too large for one line wraps under it instead of
/// losing its end.
struct DecisionMetaLine: View {
  let parts: [String]
  var toolName = ""
  var emphasizedCategory = true

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: NessaSpacing.xs) {
      WaitingMark()
      Text(parts.filter { !$0.isEmpty }.joined(separator: "  ·  "))
        .font(MessagesStyle.caption)
        .foregroundStyle(MessagesStyle.secondary)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
      if !toolName.isEmpty {
        DecisionCategoryPill(toolName: toolName, emphasized: emphasizedCategory)
      }
    }
  }
}

/// The bottom line of a decision card: who/what on the left, the option count
/// and a chevron on the right.
struct DecisionFooter: View {
  let leading: String
  let optionCount: Int

  var body: some View {
    HStack(spacing: NessaSpacing.xs) {
      Text(leading)
        .font(MessagesStyle.caption)
        .foregroundStyle(MessagesStyle.secondary)
        .lineLimit(1)
      Spacer(minLength: NessaSpacing.xs)
      Text(optionCount == 1 ? "1 option" : "\(optionCount) options")
        .font(MessagesStyle.caption.weight(.medium))
        .foregroundStyle(NessaColor.accentInk)
      Image(systemName: "chevron.right")
        .font(MessagesStyle.smallIcon)
        .foregroundStyle(MessagesStyle.separator)
    }
  }
}
