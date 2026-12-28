import NessaDesignSystem
import SwiftUI

/// A pull request’s changed files.
struct PullFilesScreen: View {
  let context: WorkContext
  let item: GitHubItem

  var body: some View {
    WorkScreen(title: "Files changed") {
      WorkNotice("Still being built")
    }
  }
}
