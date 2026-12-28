import NessaDesignSystem
import SwiftUI

/// A clean thread row inside a Project view: status indicator on the left,
/// title (heavier while unread) + compact relative time on the first line, and a calm muted
/// preview underneath. No trailing "Waiting": its list's "Waiting on you" section says it.
struct ProjectThreadRow: View {
  enum Status {
    case waiting
    case working
    case idle
  }

  let title: String
  let preview: String
  let updatedAtMs: Double
  let status: Status
  let unread: Bool
  /// Open beside the list.
  var chosen = false

  var body: some View {
    HStack(alignment: .top, spacing: NessaSpacing.sm) {
      statusIcon
        .frame(width: MessagesStyle.rowIcon, height: MessagesStyle.rowIcon)
        .padding(.top, NessaSpacing.xxs)

      VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
        HStack(alignment: .firstTextBaseline, spacing: NessaSpacing.xs) {
          Text(title)
            .font(MessagesStyle.sidebarRow)
            .unreadEmphasis(unread: unread)
            .lineLimit(1)
            .truncationMode(.tail)
          Spacer(minLength: NessaSpacing.xs)
          Text(RelativeAge.short(sinceMs: updatedAtMs))
            .font(MessagesStyle.caption)
            .foregroundStyle(MessagesStyle.secondary)
            .fixedSize()
        }

        Text(preview)
          .font(MessagesStyle.preview)
          .foregroundStyle(MessagesStyle.secondary)
          .nessaShimmer(active: status == .working)
          .lineLimit(2)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    .padding(.vertical, MessagesStyle.agentsRowInset)
    .workChosen(chosen)
    .contentShape(Rectangle())
  }

  @ViewBuilder private var statusIcon: some View {
    switch status {
    case .waiting:
      WaitingMark()
    case .working:
      Image(systemName: "circle.dotted")
        .font(MessagesStyle.smallIcon)
        .foregroundStyle(NessaColor.accentInk)
    case .idle:
      Image(systemName: "circle.dotted")
        .font(MessagesStyle.smallIcon)
        .foregroundStyle(chosen ? MessagesStyle.secondary : MessagesStyle.separator)
    }
  }
}
