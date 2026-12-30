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

}
