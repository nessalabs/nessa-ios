import Foundation

/// A place inside one computer's work that a screen opens: a list (one chat's changed files) or
/// one thing read whole. A phone shows one at a time; an opened iPhone Duo shows the list with
/// the thing beside it.
public enum ProjectPlace: Hashable, Sendable {
  case changes(chat: String)
  case changedFile(chat: String, path: String)
  case file(project: String, path: String, line: Int? = nil)
  case pull(GitHubItem)
  case issue(GitHubItem)
  case artifact(String)
  case terminal(String)
  case page(project: String, address: String)
  case handoff(String)
  case newChat(project: String?)

  public enum Column: Sendable { case list, detail }
  /// Which of an opened Duo's two columns the place belongs in.
  public var column: Column {
    if case .changes = self { return .list }
    return .detail
  }
}
