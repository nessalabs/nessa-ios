import NessaDesignSystem
import SwiftUI

/// One issue and its comments.
struct IssueScreen: View {
  let context: WorkContext
  let item: GitHubItem

  var body: some View {
    WorkScreen(title: "Issue") {
      WorkNotice("Still being built")
    }
  }
}
