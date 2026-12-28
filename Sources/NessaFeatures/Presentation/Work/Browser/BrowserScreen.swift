import NessaDesignSystem
import SwiftUI

/// One page, loaded from the web or from the computer.
struct BrowserScreen: View {
  let context: WorkContext
  let project: String
  let address: String

  var body: some View {
    WorkScreen(title: "Page") {
      WorkNotice("Still being built")
    }
  }
}
