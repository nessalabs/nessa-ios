import NessaDesignSystem
import SwiftUI

/// The two actions a review always offers: asking for a change in words, and going on or sending
/// what was noted.
struct ReviewFoot: View {
  let context: WorkContext
  let review: ChangeReview
  /// What the light button does while there is no note to send.
  var onward: (title: String, run: () -> Void)?

  var body: some View {
    HStack(spacing: NessaSpacing.xs) {
      Button("Ask for a change", action: notes)
        .buttonStyle(WorkButtonStyle())
      if review.writtenCount > 0 {
        Button(ChangesCopy.send(review.writtenCount), action: notes)
          .buttonStyle(WorkButtonStyle(primary: true))
      } else if let onward {
        Button(onward.title, action: onward.run)
          .buttonStyle(WorkButtonStyle(primary: true))
      }
    }
    .workFoot()
  }

  private func notes() { context.open(.changeNotes(chat: review.chat)) }
}

extension View {
  /// Keeps a review current: read when its screen opens, and again when the agent stops working.
  func follows(_ review: ChangeReview, in context: WorkContext) -> some View {
    modifier(FollowsReview(review: review, context: context))
  }
}

private struct FollowsReview: ViewModifier {
  let review: ChangeReview
  let context: WorkContext
  @State private var turns = 0

  func body(content: Content) -> some View {
    let running = context.store.conversations.first { $0.id == review.chat }?.running == true
    content
      .task(id: turns) {
        if turns == 0 { await review.refreshIfOld() } else { await review.refresh() }
      }
      .onChange(of: running) { _, running in if !running { turns += 1 } }
      .onChange(of: context.store.connected) { _, connected in if connected { turns += 1 } }
  }
}

/// The names of a review's two pages, the open one bright.
struct ReviewTabs: View {
  @Binding var showsGuide: Bool

  var body: some View {
    HStack(spacing: ReviewStyle.tabGap) {
      tab("Files", chosen: !showsGuide) { showsGuide = false }
      tab("Guide", chosen: showsGuide) { showsGuide = true }
    }
    .sensoryFeedback(.selection, trigger: showsGuide)
  }

  private func tab(_ title: String, chosen: Bool, run: @escaping () -> Void) -> some View {
    Button(action: run) {
      Text(title)
        .font(chosen ? ReviewStyle.chosenTab : ReviewStyle.tab)
        .foregroundStyle(chosen ? WorkStyle.ink : WorkStyle.quietInk)
        .lineLimit(1)
        .frame(minHeight: WorkStyle.tabHeight)
        .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
    .accessibilityAddTraits(chosen ? .isSelected : [])
  }
}
