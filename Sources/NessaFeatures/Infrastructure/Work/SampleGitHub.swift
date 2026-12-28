import Foundation

actor SampleGitHub: GitHubGateway {
  static let repository = GitHubRepository("nessalabs/nessa-agent")!
  private var merged: Set<GitHubItem> = []
  private var written: [GitHubItem: [GitHubComment]] = [:]
  private var opened: [GitHubIssue] = []

  private static func item(_ number: Int) -> GitHubItem {
    GitHubItem(repository: repository, number: number)
  }

  private func pulls() -> [GitHubPull] {
    [
      pull(
        3102, "Split panes for the chat workspace", .approved, "split-panes", 58, 13, 4,
        [("Unit tests", .pass, 130), ("Desktop stories", .pass, 272), ("Lint and types", .pass, 58)]),
      pull(
        3099, "Instant updates for handed over chats", .changes, "instant-handover", 212, 40, 60,
        [
          ("Unit tests", .fail, 141), ("Windows compile", .fail, 390), ("Lint", .pass, 48),
          ("Types", .pass, 62), ("Stories in Chromium", .pass, 301),
          ("Stories in WebKit", .pass, 322), ("Models", .pass, 77), ("Docs", .pass, 12),
          ("Kani", .pass, 540),
        ]),
      pull(
        3095, "Keep the sidebar dots in step", .required, "sidebar-dots", 9, 4, 180,
        [("Unit tests", .pending, nil), ("Lint", .pass, 51)]),
    ]
  }
  private func pull(
    _ number: Int, _ title: String, _ review: GitHubPull.Review, _ branch: String,
    _ additions: Int, _ deletions: Int, _ minutes: Double,
    _ checks: [(String, GitHubCheck.State, Int?)]
  ) -> GitHubPull {
    let item = Self.item(number)
    let states = Set(checks.map(\.1))
    return GitHubPull(
      item: item, title: title, state: merged.contains(item) ? .merged : .open, review: review,
      checks: states.contains(.fail) ? .fail : states.contains(.pending) ? .pending : .pass,
      checkRuns: checks.map { GitHubCheck(name: $0.0, state: $0.1, seconds: $0.2) },
      author: "claude", branch: branch, additions: additions, deletions: deletions, comments: 1,
      updatedAtMs: sampleTime(minutesAgo: minutes),
      url: URL(string: "https://github.com/\(Self.repository)/pull/\(number)"))
  }
  private func issue(_ number: Int, _ title: String, _ labels: [String], _ minutes: Double)
    -> GitHubIssue
  {
    GitHubIssue(
      item: Self.item(number), title: title, labels: labels, author: "varuas", comments: 1,
      updatedAtMs: sampleTime(minutesAgo: minutes),
      url: URL(string: "https://github.com/\(Self.repository)/issues/\(number)"))
  }

  func feed(of repository: GitHubRepository) -> GitHubFeed {
    GitHubFeed(
      issues: opened.reversed() + [
        issue(3088, "Composer jumps when a photo is added", ["bug"], 120),
        issue(3071, "Search inside a chat", [], 1_500),
        issue(3064, "Titlebar inset on external displays", ["bug"], 3_000),
      ], pulls: pulls().filter { $0.state == .open })
  }

  func pull(_ item: GitHubItem) throws -> GitHubPullDetail {
    guard let pull = pulls().first(where: { $0.item == item }) else {
      throw WorkRefusal(code: "github_not_found")
    }
    return GitHubPullDetail(
      pull: pull, head: "4f1c2ab",
      body: "Up to four chats side by side, each with its own share of the window.\n\n<!-- made by an agent -->",
      reviews: pull.review == .required
        ? []
        : [
          GitHubReview(
            id: "1", author: "chatgpt-codex-connector[bot]",
            verdict: pull.review == .changes ? .changes : .approved,
            body: pull.review == .changes
              ? "The list is read again on every message. Follow its changes instead."
              : "The fractions always add up to one, also after a drop.",
            submittedAtMs: sampleTime(minutesAgo: 3))
        ],
      mergeable: pull.review == .approved ? .ready : .blocked, methods: [.squash, .merge])
  }

  func files(of item: GitHubItem, after: String?)
    -> (part: WorkPage<GitHubPullFile>, head: String?)
  {
    let folder = "src/desktop/workspace"
    let part = WorkPage(items: [
      GitHubPullFile(
        path: "\(folder)/model/pane-layout.ts", status: .modified, additions: 1, deletions: 1,
        patch: """
          @@ -1,3 +1,3 @@
           export function nextPane(count: number) {
          -  return count + 1
          +  return Math.min(count + 1, 4)
           }
          """),
      GitHubPullFile(
        path: "\(folder)/ui/split-panes.tsx", status: .added, additions: 3, deletions: 0,
        patch: """
          @@ -0,0 +1,3 @@
          +export function SplitPanes({ panes }: SplitPanesProps) {
          +  return <SplitView sizes={fractionsFor(panes)} />
          +}
          """),
      GitHubPullFile(
        path: "docs/panes.png", status: .added, additions: 0, deletions: 0, patch: nil),
    ])
    return (part, nil)
  }

  func description(of item: GitHubItem) -> (text: String, cut: Bool) {
    ("Adding a photo moves the message box by 12 points.\n\n1. Open a chat\n2. Add a photo\n\nThe box should stay where it is.", false)
  }
  func comments(on item: GitHubItem) -> (items: [GitHubComment], cut: Bool) {
    let said =
    [
      GitHubComment(
        id: 1, author: "mira", body: "Seen on the 17 as well.",
        createdAtMs: sampleTime(minutesAgo: 90))
    ] + (written[item] ?? [])
    return (said, false)
  }
  func comment(_ body: String, on item: GitHubItem) -> GitHubComment {
    let made = GitHubComment(
      id: 100 + (written[item]?.count ?? 0), author: "varuas", body: body,
      createdAtMs: sampleTime(minutesAgo: 0))
    written[item, default: []].append(made)
    return made
  }
  func openIssue(_ title: String, body: String, in repository: GitHubRepository) -> GitHubIssue {
    let made = issue(3103 + opened.count, title, [], 0)
    opened.append(made)
    return made
  }
  func merge(_ item: GitHubItem, head: String, by method: GitHubPullDetail.MergeMethod) {
    merged.insert(item)
  }
}
