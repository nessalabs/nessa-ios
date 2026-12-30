import NessaDesignSystem
import SwiftUI

/// A question opened from its chat to be read in full. Answered, it leads back to the chat.
struct QuestionScreen: View {
  let context: WorkContext
  let chat: String
  let review: String
  /// The question while its answer from here is on its way: the store drops it as the answer is
  /// taken, before the page goes. Answered elsewhere, it is simply no longer there.
  @State private var answering: NessaPermission?

  private var waiting: NessaPermission? {
    context.store.reviews(in: chat).first { $0.review == review }
  }

  var body: some View {
    ZStack {
      if let permission = answering ?? waiting {
        DecisionDetailView(
          permission: permission,
          source: context.store.decisionSource(for: chat),
          background: context.store.decisionBackground(for: chat)
        ) { option in
          answering = permission
          let answer = await context.store.answer(permission, option: option, in: chat)
          if answer == .taken { context.close() } else { answering = nil }
          return answer
        }
      } else {
        WorkScreen(title: context.store.chatName(chat)) {
          NessaEmptyPlace(icon: .check, title: "This question no longer waits")
        }
      }
    }
  }
}
