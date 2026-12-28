import Foundation
import Observation

/// A project's GitHub page: its repository's open pull requests and issues.
@MainActor @Observable final class GitHubPageModel {
  private(set) var feed: Loaded<GitHubFeed> = .loading
  private(set) var repository: GitHubRepository?
  private let github: (any GitHubGateway)?
  private let files: (any ProjectFilesGateway)?
  private let project: String
  private let gateway: GatewayID
  private let reads: GitHubReads

  init(context: ProjectPageContext, reads: GitHubReads = .shared) {
    github = context.place.work.github
    files = context.place.work.files
    project = context.project.channelId
    gateway = context.place.gateway
    self.reads = reads
  }

  /// The open ones; one merged on its own page leaves the list without waiting for a new one.
  var pulls: [GitHubPull] {
    (feed.value?.pulls ?? []).filter { pull in
      let key = GitHubReads.Key(gateway: gateway, item: pull.item)
      return pull.isOpen && reads.pulls[key]?.detail?.pull.isOpen != false
    }
  }
  var issues: [GitHubIssue] { (feed.value?.issues ?? []).filter(\.open) }

  func load() async {
    guard let github, let files else {
      feed = .failed(WorkCopy.notOffered)
      return
    }
    do {
      guard let name = try await files.repository(of: project).name else {
        feed = .failed(GitHubCopy.noRepository)
        return
      }
      repository = name
      let read = try await github.feed(of: name)
      reads.keep(read.issues, of: gateway)
      feed = .ready(read)
    } catch {
      if !Task.isCancelled, feed.value == nil { feed = .failed(GitHubCopy.reason(error)) }
    }
  }

  func open(_ title: String, body: String) async throws -> GitHubIssue {
    guard let github, let repository else { throw WorkRefusal.notOffered }
    let made = try await github.openIssue(title, body: body, in: repository)
    reads.keep([made], of: gateway)
    if let feed = feed.value {
      self.feed = .ready(
        GitHubFeed(issues: [made] + feed.issues, pulls: feed.pulls, truncated: feed.truncated))
    }
    return made
  }
}
