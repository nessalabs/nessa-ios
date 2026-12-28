import Foundation

/// A repository on GitHub, by its full name: "owner/name". It comes from
/// `ProjectFilesGateway.repository(of:)` or from what GitHub answers, never from a project's id,
/// for which GitHub would find nothing.
public struct GitHubRepository: Hashable, Sendable, CustomStringConvertible {
  public let name: String
  /// Nil unless `name` is an owner and a name.
  public init?(_ name: String) {
    let parts = name.split(separator: "/", omittingEmptySubsequences: false)
    guard parts.count == 2, parts.allSatisfy({ !$0.isEmpty }) else { return nil }
    self.name = name
  }
  /// The name without its owner.
  public var shortName: String { String(name.drop { $0 != "/" }.dropFirst()) }
  public var description: String { name }
}

extension GitHubRepository: Codable {
  public init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    guard let repository = GitHubRepository(try container.decode(String.self)) else {
      throw DecodingError.dataCorruptedError(
        in: container, debugDescription: "Not an owner and a name")
    }
    self = repository
  }
  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(name)
  }
}

/// One issue or pull request, by its repository and number.
public struct GitHubItem: Hashable, Sendable {
  public let repository: GitHubRepository
  public let number: Int
  public init(repository: GitHubRepository, number: Int) {
    self.repository = repository
    self.number = number
  }
}

public struct GitHubIssue: Identifiable, Hashable, Sendable {
  public var id: GitHubItem { item }
  public let item: GitHubItem
  public let title: String
  public let open: Bool
  public let labels: [String]
  public let author: String
  public let assignee: String?
  public let comments: Int
  public let updatedAtMs: Double
  public let url: URL?
  public init(
    item: GitHubItem, title: String, open: Bool = true, labels: [String] = [], author: String,
    assignee: String? = nil, comments: Int = 0, updatedAtMs: Double, url: URL? = nil
  ) {
    self.item = item
    self.title = title
    self.open = open
    self.labels = labels
    self.author = author
    self.assignee = assignee
    self.comments = comments
    self.updatedAtMs = updatedAtMs
    self.url = url
  }
}

public struct GitHubCheck: Identifiable, Hashable, Sendable {
  public enum State: String, Sendable { case pass, fail, pending }
  public var id: String { name }
  public let name: String
  public let state: State
  public let detail: String
  /// How long it ran, once it is over.
  public let seconds: Int?
  public let url: URL?
  public init(
    name: String, state: State, detail: String = "", seconds: Int? = nil, url: URL? = nil
  ) {
    self.name = name
    self.state = state
    self.detail = detail
    self.seconds = seconds
    self.url = url
  }
}

public struct GitHubPull: Identifiable, Hashable, Sendable {
  public enum State: String, Sendable { case open, draft, merged, closed }
  public enum Review: String, Sendable { case required, changes, approved }
  public var id: GitHubItem { item }
  public let item: GitHubItem
  public let title: String
  public let state: State
  public let review: Review
  public let checks: GitHubCheck.State
  public let checkRuns: [GitHubCheck]
  /// False where some checks couldn't be read; `checks` is then never `pass`.
  public let checksWhole: Bool
  public let author: String
  public let branch: String
  public let base: String
  public let additions: Int
  public let deletions: Int
  public let conflicts: Bool
  public let comments: Int
  public let updatedAtMs: Double
  public let url: URL?
  public init(
    item: GitHubItem, title: String, state: State = .open, review: Review = .required,
    checks: GitHubCheck.State = .pass, checkRuns: [GitHubCheck] = [],
    checksWhole: Bool = true, author: String, branch: String, base: String = "main", additions: Int = 0, deletions: Int = 0,
    conflicts: Bool = false, comments: Int = 0, updatedAtMs: Double, url: URL? = nil
  ) {
    self.item = item
    self.title = title
    self.state = state
    self.review = review
    self.checks = checks
    self.checkRuns = checkRuns
    self.checksWhole = checksWhole
    self.author = author
    self.branch = branch
    self.base = base
    self.additions = additions
    self.deletions = deletions
    self.conflicts = conflicts
    self.comments = comments
    self.updatedAtMs = updatedAtMs
    self.url = url
  }
}

public struct GitHubComment: Identifiable, Hashable, Sendable {
  public let id: Int
  public let author: String
  public let body: String
  public let createdAtMs: Double
  public init(id: Int, author: String, body: String, createdAtMs: Double) {
    self.id = id
    self.author = author
    self.body = body
    self.createdAtMs = createdAtMs
  }
}

/// A review on a pull request: one row, whatever it holds.
public struct GitHubReview: Identifiable, Hashable, Sendable {
  public enum Verdict: String, Sendable { case approved, changes, commented }
  public let id: String
  public let author: String
  public let verdict: Verdict
  public let body: String
  /// `body` ends before its end.
  public let cut: Bool
  public let notes: Int
  /// False where there may be more notes than `notes` counts.
  public let notesWhole: Bool
  public let submittedAtMs: Double
  public init(
    id: String, author: String, verdict: Verdict, body: String = "", cut: Bool = false, notes: Int = 0,
    notesWhole: Bool = true, submittedAtMs: Double
  ) {
    self.id = id
    self.author = author
    self.verdict = verdict
    self.body = body
    self.cut = cut
    self.notes = notes
    self.notesWhole = notesWhole
    self.submittedAtMs = submittedAtMs
  }
}

/// One file of a pull request; `patch` is nil where GitHub gives none (binary or very long).
public struct GitHubPullFile: Identifiable, Hashable, Sendable {
  public var id: String { path }
  public let path: String
  public let status: ChangedFile.Status
  public let additions: Int
  public let deletions: Int
  public let patch: String?
  /// `patch` ends before its end.
  public let cut: Bool
  public init(
    path: String, status: ChangedFile.Status, additions: Int, deletions: Int, patch: String?,
    cut: Bool = false
  ) {
    self.path = path
    self.status = status
    self.additions = additions
    self.deletions = deletions
    self.patch = patch
    self.cut = cut
  }
}

/// A pull request read whole, but for its files. `head` is the commit it was read at.
public struct GitHubPullDetail: Equatable, Sendable {
  public enum MergeMethod: String, CaseIterable, Sendable { case squash, merge, rebase }
  public enum Mergeable: String, Sendable { case ready, blocked, conflicts, checking }
  public let pull: GitHubPull
  public let head: String
  public let body: String
  /// `body` ends before its end.
  public let bodyCut: Bool
  public let reviews: [GitHubReview]
  /// Older reviews were left out.
  public let reviewsCut: Bool
  public let mergeable: Mergeable
  /// The ways this person may merge it, the repository's own preference first; none where they
  /// may not.
  public let methods: [MergeMethod]
  public init(
    pull: GitHubPull, head: String, body: String, bodyCut: Bool = false,
    reviews: [GitHubReview], reviewsCut: Bool = false, mergeable: Mergeable,
    methods: [MergeMethod]
  ) {
    self.pull = pull
    self.head = head
    self.body = body
    self.bodyCut = bodyCut
    self.reviews = reviews
    self.reviewsCut = reviewsCut
    self.mergeable = mergeable
    self.methods = methods
  }
}

public struct GitHubFeed: Equatable, Sendable {
  public let issues: [GitHubIssue]
  public let pulls: [GitHubPull]
  public let truncated: Bool
  public init(issues: [GitHubIssue], pulls: [GitHubPull], truncated: Bool = false) {
    self.issues = issues
    self.pulls = pulls
    self.truncated = truncated
  }
}

/// `github.*`: the account connected on the computer.
public protocol GitHubGateway: Sendable {
  /// The open issues and pull requests of one repository.
  func feed(of repository: GitHubRepository) async throws -> GitHubFeed
  func pull(_ item: GitHubItem) async throws -> GitHubPullDetail
  /// A part of its files, and the commit they were read at where the part tells it.
  func files(of item: GitHubItem, after: String?) async throws
    -> (part: WorkPage<GitHubPullFile>, head: String?)
  /// The text; `cut` where it ends before its end.
  func description(of item: GitHubItem) async throws -> (text: String, cut: Bool)
  /// The comments; `cut` where there are more.
  func comments(on item: GitHubItem) async throws -> (items: [GitHubComment], cut: Bool)
  func comment(_ body: String, on item: GitHubItem) async throws -> GitHubComment
  func openIssue(_ title: String, body: String, in repository: GitHubRepository) async throws
    -> GitHubIssue
  /// Merges only what was read: refused with `github_head_moved` once the branch moved on.
  func merge(_ item: GitHubItem, head: String, by method: GitHubPullDetail.MergeMethod)
    async throws
}
