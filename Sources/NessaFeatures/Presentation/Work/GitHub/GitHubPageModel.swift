import Foundation
import Observation

/// A project's GitHub page: its repository's open pull requests and issues.
@MainActor @Observable final class GitHubPageModel {
  private(set) var feed: Loaded<GitHubFeed> = .loading
  private(set) var repository: GitHubRepository?
  private let github: (any GitHubGateway)?
  private let files: (any ProjectFilesGateway)?
  private let project: GitHubReads.Project
  private let gateway: GatewayID
  private let reads: GitHubReads

  init(context: ProjectPageContext, reads: GitHubReads = .shared) {
    github = context.place.work.github
    files = context.place.work.files
    gateway = context.place.gateway
    project = GitHubReads.Project(gateway: gateway, id: context.project.channelId)
    self.reads = reads
  }

  /// The open ones; one merged on its own page leaves the list without waiting for a new one.
  var pulls: [GitHubPull] {
    (feed.value?.pulls ?? []).filter { pull in
      let key = GitHubReads.Key(gateway: gateway, item: pull.item)
      return pull.isOpen && reads.pulls[key]?.detail?.pull.isOpen != false
    }
  }
  /// What a chat is about: the pull requests of its branch, or, for a project's own chat, all.
  func pulls(on branch: String?, all: Bool) -> [GitHubPull] {
    all ? pulls : pulls.filter { $0.branch == branch }
  }
  var issues: [GitHubIssue] {
    let made = repository.flatMap {
      reads.made[GitHubReads.Home(gateway: gateway, repository: $0)]
    }
    return (made ?? []) + (feed.value?.issues ?? []).filter(\.open)
  }

  func load() async {
    guard let github, let files else {
      feed = .failed(WorkCopy.notOffered)
      return
    }
    do {
      // Linked to none, the project has no GitHub page.
      guard let name = try await reads.readRepository(of: project, from: files) else { return }
      repository = name
      let read = try await github.feed(of: name)
      reads.keep(read.issues, in: GitHubReads.Home(gateway: gateway, repository: name))
      feed = .ready(read)
    } catch {
      if !Task.isCancelled, feed.value == nil { feed = .failed(GitHubCopy.reason(error)) }
    }
  }
}
