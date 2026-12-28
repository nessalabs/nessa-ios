import NessaDesignSystem
import SwiftUI

/// The person’s unsent notes on a chat’s changes, to look over and send.
struct ChangeNotesScreen: View {
  let context: WorkContext
  let chat: String

  var body: some View {
    WorkScreen(title: "Notes") {
      WorkNotice("Still being built")
    }
  }
}
