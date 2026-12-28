import NessaDesignSystem
import SwiftUI

/// One handoff: what comes with it, and answering it.
struct HandoffScreen: View {
  let context: WorkContext
  let id: String

  var body: some View {
    WorkScreen(title: "Handoff") {
      WorkNotice("Still being built")
    }
  }
}
