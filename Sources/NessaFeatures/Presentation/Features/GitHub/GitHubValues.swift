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
  let isLoading: Bool
  let error: String?

  init(
    repositoryName: String,
    segment: GitHubSegment = .pulls,
    pulls: [GitHubPullRowValue] = [],
    issues: [GitHubIssueRowValue] = [],
    isLoading: Bool = false,
    error: String? = nil
  ) {
    self.repositoryName = repositoryName
    self.segment = segment
    self.pulls = pulls
    self.issues = issues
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

/// One CI check row inside ``PullDetailScreen``.
struct PullCheckRowValue: Identifiable, Sendable, Equatable {
  let id: String
  let name: String
  let state: GitHubCheck.State
  let detail: String
}

/// One review row inside ``PullDetailScreen``.
struct PullReviewRowValue: Identifiable, Sendable, Equatable {
  let id: String
  let author: String
  let verdict: GitHubReview.Verdict
  let body: String
}

/// One changed file row inside ``PullDetailScreen``.
struct PullChangedFileRowValue: Identifiable, Sendable, Equatable {
  var id: String { path }
  let path: String
  let additions: Int
  let deletions: Int
}

/// Explicit two-step merge confirmation gate ensuring a PR is never merged without confirmation.
struct PullMergeConfirmationState: Sendable, Equatable {
  var isConfirming: Bool = false
  var isMerging: Bool = false
  var selectedMethod: GitHubPullDetail.MergeMethod
  let canMerge: Bool

  init(
    canMerge: Bool,
    selectedMethod: GitHubPullDetail.MergeMethod = .squash
  ) {
    self.canMerge = canMerge
    self.selectedMethod = selectedMethod
  }

  mutating func requestMerge() {
    guard canMerge, !isMerging else { return }
    isConfirming = true
  }

  mutating func cancelMerge() {
    isConfirming = false
  }

  /// Transitions from confirming to merging and returns the merge method to execute.
  mutating func confirmMerge() -> GitHubPullDetail.MergeMethod? {
    guard isConfirming, canMerge, !isMerging else { return nil }
    isConfirming = false
    isMerging = true
    return selectedMethod
  }
}

/// Plain screen state for ``PullDetailScreen``.
struct PullDetailValues: Sendable, Equatable {
  let item: GitHubItem
  let number: Int
  let title: String
  let author: String
  let branch: String
  let base: String
  let stateLabel: String
  let body: String
  let additions: Int
  let deletions: Int
  let checks: [PullCheckRowValue]
  let reviews: [PullReviewRowValue]
  let files: [PullChangedFileRowValue]
  let canMerge: Bool
  let mergeableLabel: String
  let methods: [GitHubPullDetail.MergeMethod]
  let isMerging: Bool
  let error: String?

  init(
    item: GitHubItem,
    number: Int,
    title: String,
    author: String,
    branch: String,
    base: String,
    stateLabel: String,
    body: String = "",
    additions: Int = 0,
    deletions: Int = 0,
    checks: [PullCheckRowValue] = [],
    reviews: [PullReviewRowValue] = [],
    files: [PullChangedFileRowValue] = [],
    canMerge: Bool = false,
    mergeableLabel: String = "Checking",
    methods: [GitHubPullDetail.MergeMethod] = [],
    isMerging: Bool = false,
    error: String? = nil
  ) {
    self.item = item
    self.number = number
    self.title = title
    self.author = author
    self.branch = branch
    self.base = base
    self.stateLabel = stateLabel
    self.body = body
    self.additions = additions
    self.deletions = deletions
    self.checks = checks
    self.reviews = reviews
    self.files = files
    self.canMerge = canMerge
    self.mergeableLabel = mergeableLabel
    self.methods = methods
    self.isMerging = isMerging
    self.error = error
  }

  static func from(
    _ detail: GitHubPullDetail,
    files: [GitHubPullFile],
    isMerging: Bool = false,
    error: String? = nil
  ) -> PullDetailValues {
    let stateLabel: String = switch detail.pull.state {
    case .open: "Open"
    case .draft: "Draft"
    case .merged: "Merged"
    case .closed: "Closed"
    }
    let mergeableLabel: String = switch detail.mergeable {
    case .ready: "Ready to merge"
    case .blocked: "Merge blocked"
    case .conflicts: "Has conflicts"
    case .checking: "Checking mergeability"
    }
    let canMerge = detail.pull.state == .open && detail.mergeable == .ready && !detail.methods.isEmpty
    return PullDetailValues(
      item: detail.pull.item,
      number: detail.pull.item.number,
      title: detail.pull.title,
      author: detail.pull.author,
      branch: detail.pull.branch,
      base: detail.pull.base,
      stateLabel: stateLabel,
      body: detail.body,
      additions: detail.pull.additions,
      deletions: detail.pull.deletions,
      checks: detail.pull.checkRuns.map {
        PullCheckRowValue(id: $0.id, name: $0.name, state: $0.state, detail: $0.detail)
      },
      reviews: detail.reviews.map {
        PullReviewRowValue(id: $0.id, author: $0.author, verdict: $0.verdict, body: $0.body)
      },
      files: files.map {
        PullChangedFileRowValue(path: $0.path, additions: $0.additions, deletions: $0.deletions)
      },
      canMerge: canMerge,
      mergeableLabel: mergeableLabel,
      methods: detail.methods,
      isMerging: isMerging,
      error: error
    )
  }
}

/// Callbacks passed from ``GitHubCoordinator`` into ``GitHubScreen``.
@MainActor
struct GitHubActions {
  let selectSegment: (GitHubSegment) -> Void
  let openPull: (GitHubItem) -> Void
  let openIssue: (GitHubItem) -> Void
  let refresh: () async -> Void

  init(
    selectSegment: @escaping (GitHubSegment) -> Void = { _ in },
    openPull: @escaping (GitHubItem) -> Void = { _ in },
    openIssue: @escaping (GitHubItem) -> Void = { _ in },
    refresh: @escaping () async -> Void = {}
  ) {
    self.selectSegment = selectSegment
    self.openPull = openPull
    self.openIssue = openIssue
    self.refresh = refresh
  }
}

/// Callbacks passed from ``PullDetailCoordinator`` into ``PullDetailScreen``.
@MainActor
struct PullDetailActions {
  let back: (() -> Void)?
  let merge: (GitHubPullDetail.MergeMethod) -> Void
  let openFile: (String) -> Void
  let retry: () -> Void

  init(
    back: (() -> Void)? = nil,
    merge: @escaping (GitHubPullDetail.MergeMethod) -> Void = { _ in },
    openFile: @escaping (String) -> Void = { _ in },
    retry: @escaping () -> Void = {}
  ) {
    self.back = back
    self.merge = merge
    self.openFile = openFile
    self.retry = retry
  }
}
