import NessaDesignSystem
import SwiftUI

/// The top-bar control that opens a project's threads: the chats glyph and how
/// many threads there are, with an amber dot when one is waiting on the person.
struct ProjectThreadsButton: View {
  let count: Int
  let waiting: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: NessaSpacing.xxs) {
        NessaIcon(.chats, size: MessagesStyle.rowIcon)
          .overlay(alignment: .topTrailing) {
            if waiting {
              Circle()
                .fill(NessaColor.warning)
                .stroke(MessagesStyle.background, lineWidth: MessagesStyle.rowDivider * 2)
                .frame(width: MessagesStyle.statusDot, height: MessagesStyle.statusDot)
                .offset(x: NessaSpacing.xxs, y: -NessaSpacing.xxs / 2)
                .transition(.scale.combined(with: .opacity))
            }
          }
        if count > 0 {
          Text(count, format: .number)
            .font(MessagesStyle.caption.weight(.semibold).monospacedDigit())
            .contentTransition(.numericText())
        }
      }
      .foregroundStyle(MessagesStyle.foreground)
    }
    .buttonStyle(.nessaPress)
    .accessibilityLabel(waiting ? "Threads, \(count), one waiting on you" : "Threads, \(count)")
  }
}
