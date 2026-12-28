import NessaDesignSystem
import SwiftUI

/// One pull request: what it does, its checks, its reviews, and merging it.
struct PullScreen: View {
  let context: WorkContext
  let item: GitHubItem
  let project: String?

  var body: some View {
    WorkScreen(title: "Pull request") {
      WorkNotice("Still being built")
    }
  }
}
