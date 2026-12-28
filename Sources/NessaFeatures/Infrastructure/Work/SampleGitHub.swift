import Foundation

actor SampleGitHub: GitHubGateway {
  private static let repository = "nessalabs/nessa-agent"
  private var merged: Set<GitHubItem> = []
  private var written: [GitHubItem: [GitHubComment]] = [:]

  private func pulls() -> [GitHubPull] {
    [
      pull(3102, "Split panes for the chat workspace", .pending, "split-panes", 58, 13, 4),
      pull(3098, "Read a chat's history without asking", .pass, "chat-history", 212, 40, 60),
    ]
  }
  private func pull(
    _ number: Int, _ title: String, _ checks: GitHubCheck.State, _ branch: String,
    _ additions: Int, _ deletions: Int, _ minutes: Double
  ) -> GitHubPull {
    let item = GitHubItem(repository: Self.repository, number: number)
    return GitHubPull(
      item: item, title: title, state: merged.contains(item) ? .merged : .open,
      review: checks == .pass ? .approved : .required, checks: checks,
      checkRuns: [
        GitHubCheck(name: "Tests", state: checks, detail: "4 min"),
        GitHubCheck(name: "Lint", state: .pass, detail: "1 min"),
      ], author: "varuas", branch: branch, additions: additions, deletions: deletions,
      updatedAtMs: sampleTime(minutesAgo: minutes))
  }

  func connected() -> Bool { true }
  func feed(of project: String) -> GitHubFeed {
    GitHubFeed(
      issues: [
        GitHubIssue(
          item: GitHubItem(repository: Self.repository, number: 3088),
          title: "Composer jumps when a photo is added", labels: ["bug"], author: "varuas",
          comments: 2, updatedAtMs: sampleTime(minutesAgo: 120)),
        GitHubIssue(
          item: GitHubItem(repository: Self.repository, number: 3071),
          title: "Search inside a chat", author: "varuas", updatedAtMs: sampleTime(minutesAgo: 1_500)),
      ], pulls: pulls())
  }
  func pull(_ item: GitHubItem) throws -> GitHubPullDetail {
    guard let pull = pulls().first(where: { $0.item == item }) else {
      throw WorkRefusal(code: "github_not_found")
    }
    return GitHubPullDetail(
      pull: pull, head: "4f1c2ab", body: "Up to four chats side by side.",
      reviews: [
        GitHubReview(
          id: 1, author: "codex", verdict: .commented, body: "One suggestion.", notes: 1,
          submittedAtMs: sampleTime(minutesAgo: 3))
      ],
      files: [
        GitHubPullFile(
          path: "src/pane-layout.ts", status: .modified, additions: 1, deletions: 1,
          patch: "@@ -1,3 +1,3 @@\n export function nextPane(count: number) {\n-  return count + 1\n+  return Math.min(count + 1, 4)\n }")
      ], mergeable: pull.checks == .pass ? .ready : .checking, methods: [.squash, .merge])
  }
  func description(of item: GitHubItem) -> String { "Adding a photo moves the message box by 12 points." }
  func comments(on item: GitHubItem) -> [GitHubComment] {
    [
      GitHubComment(
        id: 1, author: "mira", body: "Seen on the 17 as well.",
        createdAtMs: sampleTime(minutesAgo: 90))
    ] + (written[item] ?? [])
  }
  func comment(_ body: String, on item: GitHubItem) -> GitHubComment {
    let made = GitHubComment(
      id: 100 + (written[item]?.count ?? 0), author: "varuas", body: body,
      createdAtMs: sampleTime(minutesAgo: 0))
    written[item, default: []].append(made)
    return made
  }
  func merge(_ item: GitHubItem, head: String, by method: GitHubPullDetail.MergeMethod) {
    merged.insert(item)
  }
}
