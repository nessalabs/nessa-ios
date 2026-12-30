import NessaDesignSystem
import SwiftUI

/// A question opened from its chat to be read in full. Answered, it leads back to the chat.
struct QuestionScreen: View {
  let context: WorkContext
  let chat: String
  let review: String
  /// The question as last seen. The store drops it as its answer is taken, before the page goes.
  @State private var seen: NessaPermission?

  private var waiting: NessaPermission? {
    context.store.reviews(in: chat).first { $0.review == review }
  }

  var body: some View {
    let waiting = waiting
    ZStack {
      if let permission = waiting ?? seen {
        DecisionDetailView(
          permission: permission,
          source: context.store.decisionSource(for: chat),
          background: context.store.decisionBackground(for: chat)
        ) { option in
          let answer = await context.store.answer(permission, option: option, in: chat)
          if answer == .taken { context.close() }
          return answer
        }
      } else {
        WorkScreen(title: context.store.chatName(chat)) {
          NessaEmptyPlace(icon: .check, title: "This question no longer waits")
        }
      }
    }
    .onChange(of: waiting, initial: true) { _, waiting in
      if let waiting { seen = waiting }
    }
  }
}
