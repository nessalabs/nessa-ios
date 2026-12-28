import Foundation

/// `github.*` on the live connection: the account connected on the computer.
struct GatewayGitHub: GitHubGateway {
  let client: NessaGatewayClient

  private struct ItemParams: Encodable {
    let repository: GitHubRepository
    let number: Int
    init(_ item: GitHubItem) {
      repository = item.repository
      number = item.number
    }
  }

  func feed(of repository: GitHubRepository) async throws -> GitHubFeed {
    struct Params: Encodable { let repositories: [GitHubRepository] }
    struct Answer: Decodable {
      let issues: [GitHubIssueDTO]
      let pullRequests: [PullDTO]
      let moreIssuesIn: [String]
      let morePullRequestsIn: [String]
      let truncated: Bool
    }
    let answer: Answer = try await client.workRequest(
      "github.getFeed", params: Params(repositories: [repository]))
    return GitHubFeed(
      issues: answer.issues.map(\.issue), pulls: answer.pullRequests.map(\.pull),
      truncated: answer.truncated || !answer.moreIssuesIn.isEmpty
        || !answer.morePullRequestsIn.isEmpty)
  }

  func pull(_ item: GitHubItem) async throws -> GitHubPullDetail {
    struct Answer: Decodable {
      struct Review: Decodable {
        let id: Int
        let author: String
        let verdict: String
        let body: String
        let notes: Int
        let submittedAtMs: Double
      }
      let pull: PullDTO
      let head: String
      let body: String
      let reviews: [Review]
      let mergeable: String
      let methods: [String]
    }
    let answer: Answer = try await client.workRequest("github.getPull", params: ItemParams(item))
    return GitHubPullDetail(
      pull: answer.pull.pull, head: answer.head, body: answer.body,
      reviews: answer.reviews.map {
        GitHubReview(
          id: $0.id, author: $0.author, verdict: .init(rawValue: $0.verdict) ?? .commented,
          body: $0.body, notes: $0.notes, submittedAtMs: $0.submittedAtMs)
      },
      // An answer this phone doesn't know never reads as "go ahead".
      mergeable: .init(rawValue: answer.mergeable) ?? .blocked,
      methods: answer.methods.compactMap(GitHubPullDetail.MergeMethod.init))
  }

  func files(of item: GitHubItem, after: String?) async throws -> WorkPage<GitHubPullFile> {
    struct Params: Encodable {
      let repository: GitHubRepository
      let number: Int
      let after: Int?
    }
    struct Answer: Decodable {
      struct File: Decodable {
        let path: String
        let status: String
        let additions: Int
        let deletions: Int
        let patch: String?
      }
      let items: [File]
      let next: Int?
    }
    let answer: Answer = try await client.workRequest(
      "github.listPullFiles",
      params: Params(
        repository: item.repository, number: item.number, after: after.flatMap { Int($0) }))
    return WorkPage(
      items: answer.items.map {
        GitHubPullFile(
          path: $0.path, status: .init(rawValue: $0.status) ?? .modified, additions: $0.additions,
          deletions: $0.deletions, patch: $0.patch)
      }, next: answer.next.map(String.init))
  }

  func description(of item: GitHubItem) async throws -> String {
    struct Answer: Decodable { let body: String }
    let answer: Answer = try await client.workRequest(
      "github.getDescription", params: ItemParams(item))
    return answer.body
  }

  func comments(on item: GitHubItem) async throws -> [GitHubComment] {
    struct Answer: Decodable { let items: [CommentDTO] }
    let answer: Answer = try await client.workRequest(
      "github.listComments", params: ItemParams(item))
    return answer.items.map(\.comment)
  }

  func comment(_ body: String, on item: GitHubItem) async throws -> GitHubComment {
    struct Params: Encodable {
      let repository: GitHubRepository
      let number: Int
      let body: String
    }
    struct Answer: Decodable { let comment: CommentDTO }
    let answer: Answer = try await client.workRequest(
      "github.addComment",
      params: Params(repository: item.repository, number: item.number, body: body))
    return answer.comment.comment
  }

  func openIssue(_ title: String, body: String, in repository: GitHubRepository) async throws
    -> GitHubIssue
  {
    struct Params: Encodable {
      var requestId = ""
      let repository: GitHubRepository
      let title: String
      let body: String
    }
    struct Answer: Decodable { let issue: GitHubIssueDTO }
    let answer: Answer = try await client.workAction(
      "github.createIssue", Params(repository: repository, title: title, body: body)
    ) { $0.requestId = $1 }
    return answer.issue.issue
  }

  func merge(_ item: GitHubItem, head: String, by method: GitHubPullDetail.MergeMethod) async throws
  {
    struct Params: Encodable {
      var requestId = ""
      let repository: GitHubRepository
      let number: Int
      let head: String
      let method: String
    }
    struct Answer: Decodable { let merged: Bool }
    let answer: Answer = try await client.workAction(
      "github.mergePull",
      Params(
        repository: item.repository, number: item.number, head: head, method: method.rawValue)
    ) { $0.requestId = $1 }
    guard answer.merged else { throw WorkRefusal(code: "github_not_mergeable") }
  }
}

private struct GitHubIssueDTO: Decodable {
  let number: Int
  let repository: GitHubRepository
  let title: String
  let state: String
  let labels: [String]
  let assignee: String?
  let author: String
  let comments: Int
  let updatedAtMs: Double
  let url: String

  var issue: GitHubIssue {
    GitHubIssue(
      item: GitHubItem(repository: repository, number: number), title: title,
      open: state == "open", labels: labels, author: author, assignee: assignee,
      comments: comments, updatedAtMs: updatedAtMs, url: URL(string: url))
  }
}

private struct PullDTO: Decodable {
  struct Check: Decodable {
    let name: String
    let status: String
    let detail: String
    let durationSeconds: Int?
    let url: String?
  }
  let number: Int
  let repository: GitHubRepository
  let title: String
  let state: String
  let review: String
  let checks: String
  let checkRuns: [Check]
  let author: String
  let branch: String
  let base: String
  let additions: Int
  let deletions: Int
  let hasConflicts: Bool
  let comments: Int
  let updatedAtMs: Double
  let url: String

  var pull: GitHubPull {
    GitHubPull(
      item: GitHubItem(repository: repository, number: number), title: title,
      state: .init(rawValue: state) ?? .closed, review: .init(rawValue: review) ?? .required,
      checks: .init(rawValue: checks) ?? .pending,
      checkRuns: checkRuns.map {
        GitHubCheck(
          name: $0.name, state: .init(rawValue: $0.status) ?? .pending, detail: $0.detail,
          seconds: $0.durationSeconds, url: $0.url.flatMap { URL(string: $0) })
      }, author: author, branch: branch, base: base, additions: additions, deletions: deletions,
      conflicts: hasConflicts, comments: comments, updatedAtMs: updatedAtMs, url: URL(string: url))
  }
}

private struct CommentDTO: Decodable {
  let id: Int
  let author: String
  let body: String
  let createdAtMs: Double
  var comment: GitHubComment {
    GitHubComment(id: id, author: author, body: body, createdAtMs: createdAtMs)
  }
}
