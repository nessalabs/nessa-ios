import NessaDesignSystem
import SwiftUI

/// A chat’s changed files, and the agent’s guide through them.
struct ChangesScreen: View {
  let context: WorkContext
  let chat: String

  var body: some View {
    WorkScreen(title: "Changes") {
      WorkNotice("Still being built")
    }
  }
}
