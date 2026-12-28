import NessaDesignSystem
import SwiftUI

enum GitHubCopy {
  static func reason(_ error: any Error) -> String {
    switch (error as? WorkRefusal)?.code {
    case "github_not_connected", "not_supported":
      "Connect GitHub in Nessa’s settings on your computer to see this here."
    case "vault_locked": "Unlock Nessa on your computer to see GitHub here."
    case "github_unreachable": "Your computer couldn’t reach GitHub. Try again."
    case "github_not_found": "This isn’t on GitHub any more, or your account can’t see it."
    case "github_rejected": "GitHub refused this for your account."
    case "github_too_long": "This is too long to send. Make it shorter and try again."
    case "github_head_moved":
      "The branch changed since you opened this. Look at it again before merging."
    case "github_not_mergeable": "GitHub doesn’t allow merging this right now."
    case "audit_unavailable":
      "Your computer couldn’t keep a record of this. Look on GitHub before trying again."
    default: WorkCopy.reason(error)
    }
  }

  static let cut = "The rest is on GitHub."
  static let noRepository = "This project’s folder isn’t linked to a repository on GitHub."
}

extension GitHubTone {
  @MainActor var ink: Color {
    switch self {
    case .good: WorkStyle.addedInk
    case .bad: WorkStyle.removedInk
    case .waiting: NessaColor.warning
    case .quiet: WorkStyle.quietInk
    }
  }
}

extension GitHubPull.State {
  /// The color of its mark, as GitHub's own: green while open, gray for a draft.
  @MainActor var ink: Color {
    switch self {
    case .open: WorkStyle.addedInk
    case .draft: WorkStyle.quietInk
    case .merged: GitHubStyle.mergedInk
    case .closed: WorkStyle.removedInk
    }
  }
}

extension GitHubPullDetail.MergeMethod {
  var name: String {
    switch self {
    case .squash: "Squash and merge"
    case .merge: "Merge with a merge commit"
    case .rebase: "Rebase and merge"
    }
  }
}
