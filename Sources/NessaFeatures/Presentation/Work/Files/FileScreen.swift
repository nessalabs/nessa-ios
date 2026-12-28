import NessaDesignSystem
import SwiftUI

/// One file of a project, to read and to ask about.
struct FileScreen: View {
  let context: WorkContext
  let project: String
  let path: String
  let line: Int?

  var body: some View {
    WorkScreen(title: path.split(separator: "/").last.map(String.init) ?? path) {
      WorkNotice("Still being built")
    }
  }
}
