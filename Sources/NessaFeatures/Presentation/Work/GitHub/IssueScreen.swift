import NessaDesignSystem
import SwiftUI

/// One issue and its comments.
struct IssueScreen: View {
  let context: WorkContext
  let item: GitHubItem
  let project: String?

  var body: some View {
    WorkScreen(title: "Issue") {
      WorkNotice("Still being built")
    }
  }
}
