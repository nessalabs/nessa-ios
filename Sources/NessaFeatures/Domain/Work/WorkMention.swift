import Foundation

/// Something a message can name for the agent: a file by its path, an issue or a pull request
/// by its number.
public struct WorkMention: Identifiable, Hashable, Sendable {
  public enum Kind: String, CaseIterable, Sendable { case pull, issue, file }
  public var id: String { kind.rawValue + text }
  public let kind: Kind
  /// What goes into the message.
  public let text: String
  public let title: String
  public let detail: String
  public init(kind: Kind, text: String, title: String, detail: String) {
    self.kind = kind
    self.text = text
    self.title = title
    self.detail = detail
  }

  /// What `feed` holds for `words`, newest first, by title or number; closed ones are left to
  /// a search. With several repositories a number alone is not enough, so each says its own.
  public static func items(in feed: GitHubFeed, matching words: String) -> [WorkMention] {
    let words = words.trimmingCharacters(in: .whitespaces)
    let repositories = Set((feed.issues.map(\.item) + feed.pulls.map(\.item)).map(\.repository))
    func name(_ item: GitHubItem) -> String {
      (repositories.count > 1 ? item.repository.name : "") + "#\(item.number)"
    }
    func wanted(_ item: GitHubItem, _ title: String, open: Bool) -> Bool {
      words.isEmpty
        ? open : title.localizedCaseInsensitiveContains(words) || name(item).contains(words)
    }
    let pulls = feed.pulls.filter {
      wanted($0.item, $0.title, open: $0.state == .open || $0.state == .draft)
    }.sorted { $0.updatedAtMs > $1.updatedAtMs }.map {
      WorkMention(
        kind: .pull, text: name($0.item), title: $0.title, detail: "\(name($0.item)), \($0.branch)")
    }
    let issues = feed.issues.filter { wanted($0.item, $0.title, open: $0.open) }
      .sorted { $0.updatedAtMs > $1.updatedAtMs }.map {
        WorkMention(
          kind: .issue, text: name($0.item), title: $0.title,
          detail: ([name($0.item)] + $0.labels).joined(separator: ", "))
      }
    return pulls + issues
  }

  /// The files among `matches`, each once however many of its lines were found.
  public static func files(in matches: [FileMatch]) -> [WorkMention] {
    var seen: Set<String> = []
    return matches.filter { seen.insert($0.path).inserted }.map { match in
      let parts = match.path.split(separator: "/")
      return WorkMention(
        kind: .file, text: match.path, title: String(parts.last ?? Substring(match.path)),
        detail: parts.dropLast().joined(separator: "/"))
    }
  }

  /// `message` with the mention at its end, a space on either side.
  public func added(to message: String) -> String {
    let gap = message.isEmpty || message.last?.isWhitespace == true ? "" : " "
    return message + gap + text + " "
  }
}
