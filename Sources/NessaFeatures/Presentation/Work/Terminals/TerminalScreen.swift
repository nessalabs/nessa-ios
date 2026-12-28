import NessaDesignSystem
import SwiftUI

/// One terminal’s text, and typing into it.
struct TerminalScreen: View {
  let context: WorkContext
  let id: String

  var body: some View {
    WorkScreen(title: "Terminal") {
      WorkNotice("Still being built")
    }
  }
}
