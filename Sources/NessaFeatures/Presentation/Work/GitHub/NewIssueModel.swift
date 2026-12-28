import Foundation
import Observation

/// Writing one new issue in a repository. What is written outlives its screen, and stays until
/// GitHub has it.
@MainActor @Observable final class NewIssueModel {
  struct Draft: Equatable {
    var title = ""
    var text = ""
  }

  struct Writing {
    var draft = Draft()
    var creating = false
    var failure: String?
  }

  private let port: (any GitHubGateway)?
  private let key: GitHubReads.Home
  private let reads: GitHubReads

  init(port: (any GitHubGateway)?, key: GitHubReads.Home, reads: GitHubReads = .shared) {
    self.port = port
    self.key = key
    self.reads = reads
  }

  private var writing: Writing {
    get { reads.writing[key] ?? Writing() }
    set { reads.writing[key] = newValue }
  }
  var draft: Draft {
    get { writing.draft }
    set { writing.draft = newValue }
  }
  var creating: Bool { writing.creating }
  var failure: String? { writing.failure }
  var ready: Bool { !creating && !Self.trimmed(draft.title).isEmpty }

  func create() async -> GitHubIssue? {
    guard ready else { return nil }
    writing.creating = true
    writing.failure = nil
    do {
      guard let port else { throw WorkRefusal.notOffered }
      let made = try await port.openIssue(
        Self.trimmed(draft.title), body: Self.trimmed(draft.text), in: key.repository)
      reads.keep(made: made, in: key)
      reads.writing[key] = nil
      return made
    } catch {
      writing.creating = false
      writing.failure = GitHubCopy.reason(error)
      return nil
    }
  }

  private static func trimmed(_ words: String) -> String {
    words.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
