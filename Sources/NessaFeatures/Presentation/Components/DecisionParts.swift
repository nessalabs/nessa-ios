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
    case "shell": "Command"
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

/// Compact tappable decision card embedded directly inside a chat thread.
/// Tapping opens `DecisionDetailView` so the person reads the full context and
/// decides in one dedicated flow.
struct DecisionInlineCard: View {
  let permission: NessaPermission
  let onOpen: () -> Void

  var body: some View {
    Button(action: onOpen) {
      VStack(alignment: .leading, spacing: NessaSpacing.sm) {
        DecisionMetaLine(parts: ["Decision needed"], toolName: permission.toolName)
        Text(permission.title)
          .font(MessagesStyle.title)
          .foregroundStyle(MessagesStyle.foreground)
          .multilineTextAlignment(.leading)
          .fixedSize(horizontal: false, vertical: true)
        DecisionFooter(
          leading: "Review & decide", optionCount: permission.options.count, emphasized: true)
      }
      .padding(NessaSpacing.md)
      .frame(maxWidth: .infinity, alignment: .leading)
      .nessaCard()
      .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
  }
}

/// The bottom line of a decision card: who/what on the left, the option count
/// and a chevron on the right.
struct DecisionFooter: View {
  let leading: String
  let optionCount: Int
  var emphasized = false

  var body: some View {
    HStack(spacing: NessaSpacing.xs) {
      Text(leading)
        .font(MessagesStyle.caption.weight(emphasized ? .semibold : .regular))
        .foregroundStyle(emphasized ? NessaColor.accentInk : MessagesStyle.secondary)
        .lineLimit(1)
      Spacer(minLength: NessaSpacing.xs)
      Text(optionCount == 1 ? "1 option" : "\(optionCount) options")
        .font(MessagesStyle.caption.weight(.medium))
        .foregroundStyle(emphasized ? MessagesStyle.secondary : NessaColor.accentInk)
      Image(systemName: "chevron.right")
        .font(MessagesStyle.smallIcon)
        .foregroundStyle(MessagesStyle.separator)
    }
  }
}
