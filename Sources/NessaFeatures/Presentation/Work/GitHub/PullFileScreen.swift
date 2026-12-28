import NessaDesignSystem
import SwiftUI

/// One file a pull request changes.
struct PullFileScreen: View {
  let context: WorkContext
  let item: GitHubItem
  let path: String

  var body: some View {
    WorkScreen(title: path.split(separator: "/").last.map(String.init) ?? path) {
      WorkNotice("Still being built")
    }
  }
}
