import Foundation
import Observation

/// What was last read of each issue and pull request, so a list, a pull request and its files
/// show the same thing, and going back to one shows it at once while it is read again.
@MainActor @Observable final class GitHubReads {
  static let shared = GitHubReads()

  struct Key: Hashable {
    let gateway: GatewayID
    let item: GitHubItem
  }
  /// One repository, as one computer reads it.
  struct Home: Hashable {
    let gateway: GatewayID
    let repository: GitHubRepository
  }
  struct Project: Hashable {
    let gateway: GatewayID
    let id: String
  }
  struct Pull {
    var detail: GitHubPullDetail?
    /// Files are read at a head, and dropped once the pull request moved on.
    var files: Files?
  }
  struct Files: Equatable {
    let head: String
    var items: [GitHubPullFile]
    var next: String?
  }

  private(set) var pulls: [Key: Pull] = [:]
  /// Each project's repository on GitHub; nil inside where its folder is linked to none.
  private(set) var repositories: [Project: GitHubRepository?] = [:]
  private(set) var issues: [Key: GitHubIssue] = [:]
  /// Issues made here that no list has yet, newest first.
  private(set) var made: [Home: [GitHubIssue]] = [:]
  /// The issue being written in each repository, shared by every screen that writes it.
  var writing: [Home: NewIssueModel.Writing] = [:]
  @ObservationIgnored private var recent: [Key] = []
  private static let kept = 12

  /// Whether a project has a repository on GitHub, as far as was read.
  func linked(_ project: Project) -> Bool { repositories[project] != .some(nil) }

  func readRepository(of project: Project, from files: any ProjectFilesGateway) async throws
    -> GitHubRepository?
  {
    let name = try await files.repository(of: project.id).name
    if repositories[project] != .some(name) { repositories.updateValue(name, forKey: project) }
    return name
  }

  func keep(_ detail: GitHubPullDetail, for key: Key) {
    recent.removeAll { $0 == key }
    recent.append(key)
    if recent.count > Self.kept { pulls[recent.removeFirst()] = nil }
    if pulls[key]?.files?.head != detail.head { pulls[key]?.files = nil }
    pulls[key, default: Pull()].detail = detail
  }

  func keep(_ files: Files, for key: Key) {
    guard pulls[key]?.detail?.head == files.head else { return }
    // Two screens may be reading the same files: the one further along stands.
    guard files.items.count >= pulls[key]?.files?.items.count ?? 0 else { return }
    pulls[key]?.files = files
  }

  /// A repository's list, whole: an issue opened from it is shown by what the list said.
  func keep(_ issues: [GitHubIssue], in home: Home) {
    for issue in issues { self.issues[Key(gateway: home.gateway, item: issue.item)] = issue }
    made[home] = nil
  }

  func keep(made issue: GitHubIssue, in home: Home) {
    issues[Key(gateway: home.gateway, item: issue.item)] = issue
    made[home, default: []].insert(issue, at: 0)
  }
}

/// One pull request as its screens read it, all sharing what was read.
@MainActor @Observable final class PullModel {
  let key: GitHubReads.Key
  private(set) var failure: String?
  private(set) var filesFailure: String?
  private(set) var merging = false
  var mergeFailure: String?
  private let port: (any GitHubGateway)?
  private let reads: GitHubReads
  @ObservationIgnored private var readingFiles = false

  init(context: WorkContext, item: GitHubItem, reads: GitHubReads = .shared) {
    key = GitHubReads.Key(gateway: context.gateway, item: item)
    port = context.work.github
    self.reads = reads
  }
  init(port: (any GitHubGateway)?, key: GitHubReads.Key, reads: GitHubReads) {
    self.port = port
    self.key = key
    self.reads = reads
  }

  var detail: Loaded<GitHubPullDetail> {
    if let detail = reads.pulls[key]?.detail { return .ready(detail) }
    return failure.map(Loaded.failed) ?? .loading
  }
  var files: Loaded<[GitHubPullFile]> {
    if let files = reads.pulls[key]?.files { return .ready(files.items) }
    return (filesFailure ?? failure).map(Loaded.failed) ?? .loading
  }
  /// Why the files after the ones already here couldn’t be read.
  var restFailure: String? { reads.pulls[key]?.files == nil ? nil : filesFailure }
  /// Whether every file is here, so their number can be said.
  var filesWhole: Bool {
    guard let files = reads.pulls[key]?.files else { return false }
    return files.next == nil
  }

  func load() async {
    guard let port else {
      failure = WorkCopy.notOffered
      return
    }
    failure = nil
    do { reads.keep(try await port.pull(key.item), for: key) } catch {
      if !Task.isCancelled { failure = GitHubCopy.reason(error) }
      return
    }
    await settle()
  }

  /// GitHub works out whether a pull request can be merged after it is first asked, so it is
  /// asked again, each time after a longer wait, until it says.
  private func settle() async {
    for wait in [2, 4, 8, 16] {
      guard let port, detail.value?.mergeState == .checking else { return }
      do {
        try await Task.sleep(for: .seconds(wait))
        reads.keep(try await port.pull(key.item), for: key)
      } catch { return }
    }
  }

  /// The files as the pull request stands now: it is asked for its commit first, so files of an
  /// older one never stay.
  func loadFiles() async {
    guard let port else {
      filesFailure = WorkCopy.notOffered
      return
    }
    do { reads.keep(try await port.pull(key.item), for: key) } catch {
      if !Task.isCancelled, !filesWhole { filesFailure = GitHubCopy.reason(error) }
      return
    }
    await readFiles()
  }

  /// Reads the files, all of their parts, unless they are here for this very commit. When the
  /// branch moves meanwhile, the pull request and its files are read again from the start.
  func readFiles() async {
    guard let port, !readingFiles, !filesWhole, let head = detail.value?.head else { return }
    readingFiles = true
    defer { readingFiles = false }
    filesFailure = nil
    // Goes on from the parts an earlier read already gave.
    var files = reads.pulls[key]?.files ?? GitHubReads.Files(head: head, items: [], next: nil)
    var moves = 0
    do {
      while !Task.isCancelled {
        let read = try await port.files(of: key.item, after: files.next)
        if let seen = read.head, seen != files.head {
          moves += 1
          guard moves <= Self.movesFollowed else { throw WorkRefusal(code: "github_head_moved") }
          let now = try await port.pull(key.item)
          reads.keep(now, for: key)
          files = GitHubReads.Files(head: now.head, items: [], next: nil)
          continue
        }
        files.items += read.part.items
        files.next = read.part.next
        reads.keep(files, for: key)
        if files.next == nil { break }
      }
    } catch {
      if !Task.isCancelled { filesFailure = GitHubCopy.reason(error) }
    }
  }

  private static let movesFollowed = 2

  /// Merges what is on screen, and nothing that came after it.
  func merge(by method: GitHubPullDetail.MergeMethod) async {
    guard let port, let read = detail.value, read.mergeState == .ready, !merging else { return }
    merging = true
    defer { merging = false }
    do {
      try await port.merge(key.item, head: read.head, by: method)
      reads.keep(read.with(state: .merged), for: key)
    } catch {
      let reason = GitHubCopy.reason(error)
      // The answer may be what was lost, and the merge done: GitHub says which.
      if let now = try? await port.pull(key.item) { reads.keep(now, for: key) }
      if detail.value?.mergeState != .merged { mergeFailure = reason }
    }
  }
}
