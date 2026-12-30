import Foundation

/// A place inside one computer's work that a screen opens: a list (one chat's changed files) or
/// one thing read whole. A phone shows one at a time; an opened iPhone Duo shows the list with
/// the thing beside it.
public enum ProjectPlace: Hashable, Sendable {
  case changes(chat: String)
  /// The code the open page of the agent's guide is about, read beside its words.
  case changeGuide(chat: String)
  case changedFile(chat: String, path: String)
  /// The person’s unsent notes on a chat’s changes.
  case changeNotes(chat: String)
  /// One question a chat’s agent waits on, read in full.
  case question(chat: String, review: String)
  case file(project: String, path: String, line: Int? = nil)
  /// `project` is the one it was opened from: a chat about it starts there.
  case pull(GitHubItem, project: String? = nil)
  case pullFiles(GitHubItem)
  case pullFile(GitHubItem, path: String)
  case issue(GitHubItem, project: String? = nil)
  case newIssue(GitHubRepository, project: String? = nil)
  /// `chat` is the one that shows it, which only the library's list tells.
  case artifact(String, chat: String? = nil)
  case terminal(String)
  case page(project: String, address: String)
  /// `project` is the one it was opened from: a received chat goes there unless told otherwise.
  case handoff(String, project: String? = nil)
  case newChat(project: String?, draft: String? = nil)

  public enum Column: Sendable { case list, detail }
  /// Which of an opened Duo's two columns the place belongs in.
  public var column: Column {
    switch self {
    case .changes, .pullFiles: .list
    default: .detail
    }
  }
}
