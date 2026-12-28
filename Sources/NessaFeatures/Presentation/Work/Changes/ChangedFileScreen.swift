import NessaDesignSystem
import SwiftUI

/// One changed file, and the person’s notes on its lines.
struct ChangedFileScreen: View {
  let context: WorkContext
  let chat: String
  let path: String

  var body: some View {
    WorkScreen(title: path.split(separator: "/").last.map(String.init) ?? path) {
      WorkNotice("Still being built")
    }
  }
}
