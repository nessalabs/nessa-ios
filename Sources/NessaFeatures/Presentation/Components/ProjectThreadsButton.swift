import NessaDesignSystem
import SwiftUI

/// The top-bar control that opens a project's threads: the chats glyph and how
/// many threads there are, with a quiet "Waiting" when one is waiting on the person.
struct ProjectThreadsButton: View {
  let count: Int
  let waiting: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: NessaSpacing.xxs) {
        NessaIcon(.chats, size: MessagesStyle.rowIcon)
        if count > 0 {
          Text(count, format: .number)
            .font(MessagesStyle.caption.weight(.semibold).monospacedDigit())
            .contentTransition(.numericText())
        }
        if waiting {
          RowStatusAccessory(waiting: true, font: MessagesStyle.caption)
            .padding(.leading, NessaSpacing.xxs)
            .transition(.opacity)
        }
      }
      .foregroundStyle(MessagesStyle.foreground)
    }
    .buttonStyle(.nessaPress)
    .accessibilityLabel(waiting ? "Threads, \(count), one waiting on you" : "Threads, \(count)")
  }
}
