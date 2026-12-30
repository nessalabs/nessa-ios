import Foundation

/// Top-level segment choice in ``GitHubScreen``.
enum GitHubSegment: String, CaseIterable, Hashable, Sendable {
  case pulls = "Pull requests"
  case issues = "Issues"
}

/// Plain row value for one pull request in ``GitHubScreen``.
struct GitHubPullRowValue: Identifiable, Sendable, Equatable {
  let id: GitHubItem
  let number: Int
  let title: String
  let author: String
  let branchSummary: String
  let stateLabel: String
  let checksState: GitHubCheck.State
  /// What stands in its way, or that nothing does.
  let standing: String
  let additions: Int
  let deletions: Int
  let age: String
  let isSelected: Bool

  init(
    id: GitHubItem,
    number: Int,
    title: String,
    author: String,
    branchSummary: String,
    stateLabel: String,
    checksState: GitHubCheck.State,
    standing: String = "",
    additions: Int,
    deletions: Int,
    age: String,
    isSelected: Bool = false
  ) {
    self.id = id
    self.number = number
    self.title = title
    self.author = author
    self.branchSummary = branchSummary
    self.stateLabel = stateLabel
    self.checksState = checksState
    self.standing = standing
    self.additions = additions
    self.deletions = deletions
    self.age = age
    self.isSelected = isSelected
  }

  static func from(
    _ pull: GitHubPull,
    nowMs: Double,
    isSelected: Bool = false
  ) -> GitHubPullRowValue {
    let stateLabel: String = switch pull.state {
    case .open: "Open"
    case .draft: "Draft"
    case .merged: "Merged"
    case .closed: "Closed"
    }
    return GitHubPullRowValue(
      id: pull.item,
      number: pull.item.number,
      title: pull.title,
      author: pull.author,
      branchSummary: "\(pull.branch) → \(pull.base)",
      stateLabel: stateLabel,
      checksState: pull.checks,
      standing: pull.standing.text,
      additions: pull.additions,
      deletions: pull.deletions,
      age: TodayValues.formatAge(updatedAtMs: pull.updatedAtMs, nowMs: nowMs),
      isSelected: isSelected
    )
  }
}

/// Plain row value for one issue in ``GitHubScreen``.
struct GitHubIssueRowValue: Identifiable, Sendable, Equatable {
  let id: GitHubItem
  let number: Int
  let title: String
  let author: String
  let labels: [String]
  let comments: Int
  let age: String
  let isSelected: Bool

  init(
    id: GitHubItem,
    number: Int,
    title: String,
    author: String,
    labels: [String] = [],
    comments: Int = 0,
    age: String,
    isSelected: Bool = false
  ) {
    self.id = id
    self.number = number
    self.title = title
    self.author = author
    self.labels = labels
    self.comments = comments
    self.age = age
    self.isSelected = isSelected
  }

  static func from(
    _ issue: GitHubIssue,
    nowMs: Double,
    isSelected: Bool = false
  ) -> GitHubIssueRowValue {
    GitHubIssueRowValue(
      id: issue.item,
      number: issue.item.number,
      title: issue.title,
      author: issue.author,
      labels: issue.labels,
      comments: issue.comments,
      age: TodayValues.formatAge(updatedAtMs: issue.updatedAtMs, nowMs: nowMs),
      isSelected: isSelected
    )
  }
}

/// Plain screen state for ``GitHubScreen``.
struct GitHubValues: Sendable, Equatable {
  let repositoryName: String
  let segment: GitHubSegment
  let pulls: [GitHubPullRowValue]
  let issues: [GitHubIssueRowValue]
  /// GitHub has more than these.
  let isCut: Bool
  let isLoading: Bool
  let error: String?

  init(
    repositoryName: String,
    segment: GitHubSegment = .pulls,
    pulls: [GitHubPullRowValue] = [],
    issues: [GitHubIssueRowValue] = [],
    isCut: Bool = false,
    isLoading: Bool = false,
    error: String? = nil
  ) {
    self.repositoryName = repositoryName
    self.segment = segment
    self.pulls = pulls
    self.issues = issues
    self.isCut = isCut
    self.isLoading = isLoading
    self.error = error
  }

  static func filterPulls(_ pulls: [GitHubPullRowValue], query: String) -> [GitHubPullRowValue] {
    let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard !needle.isEmpty else { return pulls }
    return pulls.filter {
      $0.title.lowercased().contains(needle)
        || $0.author.lowercased().contains(needle)
        || $0.branchSummary.lowercased().contains(needle)
        || "#\($0.number)".contains(needle)
    }
  }

  static func filterIssues(_ issues: [GitHubIssueRowValue], query: String) -> [GitHubIssueRowValue] {
    let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard !needle.isEmpty else { return issues }
    return issues.filter {
      $0.title.lowercased().contains(needle)
        || $0.author.lowercased().contains(needle)
        || $0.labels.contains(where: { $0.lowercased().contains(needle) })
        || "#\($0.number)".contains(needle)
    }
  }
}

/// Callbacks passed from ``GitHubCoordinator`` into ``GitHubScreen``.
@MainActor
struct GitHubActions {
  let selectSegment: (GitHubSegment) -> Void
  let openPull: (GitHubItem) -> Void
  let openIssue: (GitHubItem) -> Void
  let newIssue: (() -> Void)?
  let refresh: () async -> Void

  init(
    selectSegment: @escaping (GitHubSegment) -> Void = { _ in },
    openPull: @escaping (GitHubItem) -> Void = { _ in },
    openIssue: @escaping (GitHubItem) -> Void = { _ in },
    newIssue: (() -> Void)? = nil,
    refresh: @escaping () async -> Void = {}
  ) {
    self.selectSegment = selectSegment
    self.openPull = openPull
    self.openIssue = openIssue
    self.newIssue = newIssue
    self.refresh = refresh
  }
}
