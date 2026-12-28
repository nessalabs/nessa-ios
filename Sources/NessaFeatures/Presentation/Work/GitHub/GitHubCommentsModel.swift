import Foundation
import Observation

/// The comments on one issue or pull request, and writing one.
@MainActor @Observable final class GitHubCommentsModel {
  private(set) var comments: Loaded<[GitHubComment]> = .loading
  /// There are more comments than were read.
  private(set) var cut = false
  private(set) var sending = false
  var draft = ""
  var failure: String?
  private let port: (any GitHubGateway)?
  private let item: GitHubItem

  init(port: (any GitHubGateway)?, item: GitHubItem) {
    self.port = port
    self.item = item
  }

  func load() async {
    guard let port else {
      comments = .failed(WorkCopy.notOffered)
      return
    }
    do { took(try await port.comments(on: item)) } catch {
      if !Task.isCancelled, comments.value == nil { comments = .failed(GitHubCopy.reason(error)) }
    }
  }

  /// Sends the draft, which stays until GitHub has it. A lost answer doesn't mean a lost
  /// comment, so the comments are read again before saying it failed.
  func send() async {
    let taken = draft
    let text = taken.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let port, !text.isEmpty, !sending else { return }
    sending = true
    defer { sending = false }
    let known = comments.value.map { Set($0.map(\.id)) }
    do {
      let made = try await port.comment(text, on: item)
      comments = .ready((comments.value ?? []).filter { $0.id != made.id } + [made])
      clear(taken)
    } catch {
      let reason = GitHubCopy.reason(error)
      if let known, let now = try? await port.comments(on: item) {
        took(now)
        if now.items.contains(where: { !known.contains($0.id) && $0.body == text }) {
          clear(taken)
          return
        }
      }
      failure = reason
    }
  }

  private func took(_ read: (items: [GitHubComment], cut: Bool)) {
    comments = .ready(read.items)
    cut = read.cut
  }

  /// Takes what was sent out of the draft. What was written meanwhile stays: the words added
  /// after it, or all of a draft that no longer starts with it.
  private func clear(_ taken: String) {
    guard draft.hasPrefix(taken) else { return }
    draft = String(draft.dropFirst(taken.count).drop(while: \.isWhitespace))
  }
}
