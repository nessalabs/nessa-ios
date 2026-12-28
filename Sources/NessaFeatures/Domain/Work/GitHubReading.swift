import Foundation

/// How good a piece of news is, which decides its color.
public enum GitHubTone: Sendable { case good, bad, waiting, quiet }

extension GitHubPull {
  /// The same pull request in another state, such as just merged.
  public func with(state: State) -> GitHubPull {
    GitHubPull(
      item: item, title: title, state: state, review: review, checks: checks,
      checkRuns: checkRuns, checksWhole: checksWhole, author: author, branch: branch, base: base, additions: additions,
      deletions: deletions, conflicts: conflicts, comments: comments, updatedAtMs: updatedAtMs,
      url: url)
  }

  public var isOpen: Bool { state == .open || state == .draft }

  /// The one line a list says about a pull request: what stands in its way, or that nothing does.
  public var standing: (text: String, tone: GitHubTone) {
    switch state {
    case .merged: return ("Merged", .quiet)
    case .closed: return ("Closed", .quiet)
    case .open, .draft: break
    }
    if conflicts { return ("Conflicts with \(base)", .bad) }
    let checks = checksLine
    return state == .draft ? ("Draft, \(checks.text.lowercasedStart)", checks.tone) : checks
  }

  public var checksLine: (text: String, tone: GitHubTone) {
    switch checks {
    case .fail:
      let failed = checkRuns.count { $0.state == .fail }
      guard failed > 0 else { return ("Checks failed", .bad) }
      let all = checksWhole ? "of \(checkRuns.count) checks" : failed == 1 ? "check" : "checks"
      return ("\(failed) \(all) failed", .bad)
    case .pending:
      guard checksWhole || checkRuns.contains(where: { $0.state == .pending }) else {
        return ("Some checks couldn’t be read", .waiting)
      }
      return ("Checks running", .waiting)
    case .pass: return checkRuns.isEmpty ? ("No checks", .quiet) : ("All checks passed", .good)
    }
  }
}

extension String {
  fileprivate var lowercasedStart: String { prefix(1).lowercased() + dropFirst() }
}

extension [GitHubCheck] {
  /// What needs looking at first; the checks that passed after it, in the order they came.
  public var byNeed: (open: [GitHubCheck], passed: [GitHubCheck]) {
    (filter { $0.state == .fail } + filter { $0.state == .pending }, filter { $0.state == .pass })
  }
}

/// Everything one person said in reviewing a pull request, as one row.
public struct GitHubReviewer: Identifiable, Equatable, Sendable {
  public var id: String { author }
  public let author: String
  /// Their last word: a comment after an approval doesn't take the approval back.
  public let verdict: GitHubReview.Verdict
  /// The text of their newest review that has one.
  public let body: String
  /// `body` ends before its end.
  public let cut: Bool
  public let notes: Int
  /// False where there may be more notes than `notes` counts.
  public let notesWhole: Bool

  /// Those who asked for changes come first, then the rest by who spoke last.
  public static func all(in reviews: [GitHubReview]) -> [GitHubReviewer] {
    let byAuthor = Dictionary(grouping: reviews, by: \.author).mapValues {
      $0.sorted { $0.submittedAtMs < $1.submittedAtMs }
    }
    return byAuthor.values.compactMap { given -> (GitHubReviewer, Double)? in
      guard let last = given.last else { return nil }
      let decided = given.last { $0.verdict != .commented } ?? last
      let said = given.last { !GitHubText.readable($0.body).isEmpty }
      return (
        GitHubReviewer(
          author: last.author, verdict: decided.verdict,
          body: said.map { GitHubText.readable($0.body) } ?? "", cut: said?.cut ?? false,
          notes: given.reduce(0) { $0 + $1.notes },
          notesWhole: given.allSatisfy(\.notesWhole)), last.submittedAtMs
      )
    }.sorted {
      let first = $0.0.verdict == .changes
      let second = $1.0.verdict == .changes
      return first == second ? $0.1 > $1.1 : first
    }.map(\.0)
  }

  /// "Codex approved", in as few words as say it.
  public var line: String {
    let name = GitHubText.person(author)
    switch verdict {
    case .approved: return "\(name) approved"
    case .changes: return "\(name) asked for changes"
    case .commented:
      guard notes > 0 else { return "\(name) commented" }
      guard notesWhole else { return "\(name) left notes" }
      return "\(name) left \(notes) \(notes == 1 ? "note" : "notes")"
    }
  }
}

extension GitHubPullDetail {
  public enum MergeState: Equatable, Sendable {
    case ready, merged, closed
    /// GitHub hasn't worked out yet whether it can be merged: read it again soon.
    case checking
    case blocked(String)
  }

  public func with(state: GitHubPull.State) -> GitHubPullDetail {
    GitHubPullDetail(
      pull: pull.with(state: state), head: head, body: body, bodyCut: bodyCut,
      reviews: reviews, reviewsCut: reviewsCut,
      mergeable: mergeable, methods: methods)
  }

  public var mergeState: MergeState {
    switch pull.state {
    case .merged: return .merged
    case .closed: return .closed
    case .draft: return .blocked("Still a draft")
    case .open: break
    }
    if methods.isEmpty { return .blocked("Your GitHub account can’t merge here") }
    switch mergeable {
    case .ready: return .ready
    case .checking: return .checking
    case .conflicts: return .blocked("Conflicts with \(pull.base)")
    case .blocked:
      switch pull.review {
      case .changes: return .blocked("Changes were asked for")
      case .required: return .blocked("Needs an approving review")
      case .approved:
        return .blocked(pull.checks == .pass ? "GitHub blocks merging this" : pull.checksLine.text)
      }
    }
  }
}

/// GitHub's own texts, made fit to read here.
public enum GitHubText {
  /// Markdown without what GitHub never shows (comments) and the tags no reader here draws,
  /// leaving code as it is.
  public static func readable(_ markdown: String) -> String {
    var parts: [String] = []
    for (index, part) in outsideFences(markdown).enumerated() {
      guard index.isMultiple(of: 2) else {
        parts.append(part)
        continue
      }
      parts.append(
        part.replacing(/<!--(?s:.*?)-->/, with: "")
          .replacing(
            /<\/?(?i:details|summary|br|sub|sup|p|div|span|picture|source|img|a|h[1-6]|b|strong|table|tbody|thead|tr|td|th)(?:\s[^>]*)?\/?>/,
            with: ""))
    }
    return parts.joined()
      .replacing(/\n[ \t]*\n(?:[ \t]*\n)+/, with: "\n\n")
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// Alternates text and fenced code, starting with text.
  private static func outsideFences(_ markdown: String) -> [String] {
    var parts = [""]
    var fence: Substring?
    for line in markdown.replacing("\r\n", with: "\n").split(
      separator: "\n", omittingEmptySubsequences: false)
    {
      let bare = line.drop { $0 == " " }
      let mark = bare.prefix { $0 == bare.first }
      let isFence = mark.count >= 3 && (mark.first == "`" || mark.first == "~")
      if let open = fence {
        parts[parts.count - 1] += line + "\n"
        let closes = isFence && mark.first == open.first && mark.count >= open.count
        if closes, bare.dropFirst(mark.count).allSatisfy(\.isWhitespace) {
          fence = nil
          parts.append("")
        }
      } else if isFence {
        fence = mark
        parts.append(line + "\n")
      } else {
        parts[parts.count - 1] += line + "\n"
      }
    }
    return parts
  }

  /// A login as a person's name: apps lose their "[bot]", and Codex its connector's name.
  public static func person(_ login: String) -> String {
    let bare = login.hasSuffix("[bot]") ? String(login.dropLast(5)) : login
    switch bare.lowercased() {
    case "chatgpt-codex-connector", "codex": return "Codex"
    case "claude": return "Claude"
    case "coderabbitai": return "CodeRabbit"
    case "github-actions": return "GitHub Actions"
    default: return bare
    }
  }

  /// "58s", "2m 10s", "1h 4m".
  public static func duration(_ seconds: Int) -> String {
    if seconds < 60 { return "\(seconds)s" }
    if seconds < 3_600 {
      return seconds % 60 == 0 ? "\(seconds / 60)m" : "\(seconds / 60)m \(seconds % 60)s"
    }
    let minutes = seconds % 3_600 / 60
    return minutes == 0 ? "\(seconds / 3_600)h" : "\(seconds / 3_600)h \(minutes)m"
  }

  /// What an agent is asked about an issue or pull request, which it reads itself.
  public static func question(
    _ words: String, about item: GitHubItem, pull: Bool, title: String?
  ) -> String {
    let kind = pull ? "pull request" : "issue"
    let place = "https://github.com/\(item.repository.name)/\(pull ? "pull" : "issues")/\(item.number)"
    let named = title.map { " “\($0)”" } ?? ""
    return "About \(kind) #\(item.number)\(named) (\(place)):\n\n\(words)"
  }
}
