import Testing

@testable import NessaFeatures

struct ProjectPlacesValuesTests {
  // MARK: - Files

  @Test func filesBreadcrumbsAndParentPath() {
    let root = FilesValues.breadcrumbs(for: "")
    #expect(root.map(\.name) == ["Files"])
    #expect(FilesValues.parentPath(of: "") == nil)

    let nested = FilesValues.breadcrumbs(for: "Sources/NessaDesignSystem/Tokens")
    #expect(nested.map(\.name) == ["Files", "Sources", "NessaDesignSystem", "Tokens"])
    #expect(nested.map(\.path) == [
      "",
      "Sources",
      "Sources/NessaDesignSystem",
      "Sources/NessaDesignSystem/Tokens",
    ])
    #expect(FilesValues.parentPath(of: "Sources/NessaDesignSystem/Tokens") == "Sources/NessaDesignSystem")
    #expect(FilesValues.parentPath(of: "Sources") == "")
  }

  @Test func filesSortPlacesFoldersFirstAlphabetically() {
    let unsorted = [
      ProjectFile(path: "zeta.swift", kind: .file),
      ProjectFile(path: "Sources", kind: .folder),
      ProjectFile(path: "Alpha.swift", kind: .file),
      ProjectFile(path: "docs", kind: .folder),
    ]
    let sorted = FilesValues.sortEntries(unsorted)
    #expect(sorted.map(\.name) == ["docs", "Sources", "Alpha.swift", "zeta.swift"])
  }

  // MARK: - GitHub

  @Test func pullMergeConfirmationRequiresExplicitTwoStepGate() {
    var blocked = PullMergeConfirmationState(canMerge: false, selectedMethod: .squash)
    blocked.requestMerge()
    #expect(!blocked.isConfirming)
    #expect(blocked.confirmMerge() == nil)

    var ready = PullMergeConfirmationState(canMerge: true, selectedMethod: .squash)
    // Cannot confirm before requesting confirmation.
    #expect(ready.confirmMerge() == nil)
    #expect(!ready.isMerging)

    ready.requestMerge()
    #expect(ready.isConfirming)

    ready.cancelMerge()
    #expect(!ready.isConfirming)
    #expect(ready.confirmMerge() == nil)

    ready.requestMerge()
    let method = ready.confirmMerge()
    #expect(method == .squash)
    #expect(!ready.isConfirming)
    #expect(ready.isMerging)

    // Duplicate confirm while merging is ignored.
    #expect(ready.confirmMerge() == nil)
  }

  @Test func githubSegmentFilteringMatchesPullsAndIssues() {
    let repo = GitHubRepository("nessalabs/nessa-ios")!
    let pulls = [
      GitHubPullRowValue(
        id: GitHubItem(repository: repo, number: 74),
        number: 74,
        title: "Rebuild design tokens",
        author: "Varuas37",
        branchSummary: "ios-v2 → main",
        stateLabel: "Open",
        checksState: .pass,
        additions: 100,
        deletions: 10,
        age: "5m"
      ),
      GitHubPullRowValue(
        id: GitHubItem(repository: repo, number: 75),
        number: 75,
        title: "Fix reconnect timeout",
        author: "alex",
        branchSummary: "fix/sync → main",
        stateLabel: "Open",
        checksState: .pending,
        additions: 20,
        deletions: 4,
        age: "1h"
      ),
    ]
    let issues = [
      GitHubIssueRowValue(
        id: GitHubItem(repository: repo, number: 12),
        number: 12,
        title: "Support light mode",
        author: "Varuas37",
        labels: ["ui", "tokens"],
        comments: 3,
        age: "2d"
      )
    ]

    #expect(GitHubValues.filterPulls(pulls, query: "#74").map(\.number) == [74])
    #expect(GitHubValues.filterPulls(pulls, query: "fix/sync").map(\.number) == [75])
    #expect(GitHubValues.filterIssues(issues, query: "tokens").map(\.number) == [12])
    #expect(GitHubValues.filterIssues(issues, query: "missing").isEmpty)
  }

  // MARK: - Handoffs

  @Test func handoffDetailMapsOfferAndWishActions() {
    let now = 10_000_000_000.0
    let offer = Handoff(
      id: "h-offer",
      offered: true,
      side: .received,
      stage: .asked,
      person: "Alex",
      title: "Flaky sync test",
      bytes: 4096,
      atMs: now - 120_000,
      note: "Check reconnect logs"
    )
    let offerDetail = HandoffDetailValues.from(offer, nowMs: now)
    #expect(offerDetail.canAcceptOrDecline)
    #expect(offerDetail.primaryActionTitle == "Accept")
    #expect(offerDetail.secondaryActionTitle == "Decline")
    #expect(offerDetail.directionLabel == "From")
    #expect(offerDetail.sizeLabel == "4 KB")

    let sent = Handoff(
      id: "h-sent",
      offered: false,
      side: .given,
      stage: .theirs,
      person: "Sam",
      title: "Draft PR",
      chat: "chat-1",
      atMs: now - 3_600_000
    )
    let sentDetail = HandoffDetailValues.from(sent, nowMs: now)
    #expect(!sentDetail.canAcceptOrDecline)
    #expect(sentDetail.wish == .takeBack)
    #expect(sentDetail.primaryActionTitle == "Take back")
    #expect(sentDetail.secondaryActionTitle == nil)
    #expect(sentDetail.directionLabel == "To")
  }
}
