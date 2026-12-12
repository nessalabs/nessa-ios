import NessaDesignSystem
import SwiftUI

/// The top-bar control that opens a project's threads, tasks and artifacts:
/// just the chats glyph, keeping the bar quiet while VoiceOver still announces
/// the thread count and waiting state.
struct ProjectThreadsButton: View {
  let count: Int
  let waiting: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      NessaIcon(.chats, size: MessagesStyle.rowIcon)
        .foregroundStyle(MessagesStyle.foreground)
    }
    .buttonStyle(.nessaPress)
    .accessibilityLabel(waiting ? "Threads, \(count), one waiting on you" : "Threads, \(count)")
  }
}
