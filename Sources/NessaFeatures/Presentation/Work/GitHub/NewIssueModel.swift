import Foundation
import Observation

/// Writing one new issue in a repository. What is written outlives its screen, and stays until
/// GitHub has it.
@MainActor @Observable final class NewIssueModel {
  struct Draft: Equatable {
    var title = ""
    var text = ""
  }

  private(set) var creating = false
  private(set) var failure: String?
  private let port: (any GitHubGateway)?
  private let key: GitHubReads.Home
  private let reads: GitHubReads

  init(port: (any GitHubGateway)?, key: GitHubReads.Home, reads: GitHubReads = .shared) {
    self.port = port
    self.key = key
    self.reads = reads
  }

  var draft: Draft {
    get { reads.drafts[key] ?? Draft() }
    set { reads.drafts[key] = newValue }
  }
  var ready: Bool { !creating && !Self.trimmed(draft.title).isEmpty }

  func create() async -> GitHubIssue? {
    guard ready else { return nil }
    creating = true
    failure = nil
    defer { creating = false }
    do {
      guard let port else { throw WorkRefusal.notOffered }
      let made = try await port.openIssue(
        Self.trimmed(draft.title), body: Self.trimmed(draft.text), in: key.repository)
      reads.keep(made: made, in: key)
      reads.drafts[key] = nil
      return made
    } catch {
      failure = GitHubCopy.reason(error)
      return nil
    }
  }

  private static func trimmed(_ words: String) -> String {
    words.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
