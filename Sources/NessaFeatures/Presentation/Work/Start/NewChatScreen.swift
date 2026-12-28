import NessaDesignSystem
import SwiftUI

/// Starting a chat: where it runs, who does it, and what it may do.
struct NewChatScreen: View {
  let context: WorkContext
  let project: String?
  let draft: String?

  var body: some View {
    WorkScreen(title: "New chat") {
      WorkNotice("Still being built")
    }
  }
}
