import Foundation

/// What a waiting review asks, laid out so a person can judge it: a plain question, why, exactly
/// what would happen, and the answers it takes. Nothing the agent gave is left out; what has no
/// place of its own is listed by name.
public struct ApprovalRequest: Sendable, Equatable {
  public enum Subject: Sendable, Equatable {
    case command(String)
    case change(NessaTool.Change)
    case message(String)
    case none
  }
  public struct Field: Identifiable, Sendable, Equatable {
    public var id: String { name }
    public let name: String
    public let value: String
  }
  public let title: String
  public let detail: String?
  public let subject: Subject
  public let fields: [Field]
  public let commits: [NessaPermission.Push.Commit]
  /// Commits the push also carries that aren't listed.
  public let moreCommits: Int
  /// The narrowest answers: allow this once, and refuse it.
  public let allow: NessaPermission.Option?
  public let deny: NessaPermission.Option?
  /// Every other answer offered, in order.
  public let others: [NessaPermission.Option]

  public init(_ permission: NessaPermission) {
    let input = StepWords.arguments(permission.argumentsJson)
    var taken: Set<String> = []
    var title = permission.title
    var detail: String?
    var subject = Subject.none
    func text(_ keys: [String]) -> String? {
      guard let key = keys.first(where: { input[$0] is String }) else { return nil }
      taken.insert(key)
      return (input[key] as? String).map(StepWords.unmasked)
    }

    if let publish = permission.publish {
      title = (publish.pageId == nil ? "Publish" : "Update") + " \(publish.title)?"
      detail = publish.words
      taken = Set(input.keys)
    } else if let browser = permission.browser {
      title = browser.title
      detail = browser.detail
      taken = Set(input.keys)
      if let steps = browser.lines { subject = .command(steps) }
    } else if permission.ask == "message" {
      title = "Send this message as you?"
      subject = .message(text(["text"]) ?? StepWords.unmasked(permission.argumentsJson))
    } else if let command = StepWords.command(in: input) {
      title = "Run this command?"
      subject = .command(StepWords.unmasked(command))
      for key in ["command", "cmd", "script"] where input[key] != nil {
        taken.insert(key)
        break
      }
      detail = text(["reason", "description", "justification"])
      if let push = permission.push {
        title = push.title
        detail = push.detail
      }
    } else if let path = text(["file_path", "path", "filePath"]),
      let after = text(["new_string", "content", "new_text", "newText"])
    {
      let before = text(["old_string", "old_text", "oldText"])
      title = (before == nil ? "Write " : "Change ") + StepWords.name(path) + "?"
      detail = path == StepWords.name(path) ? nil : path
      subject = .change(NessaTool.Change(path: path, before: before, after: after))
    } else if let address = text(["url", "uri"]), let host = URL(string: address)?.host() {
      title = "Open \(host)?"
      subject = .command(address)
      detail = text(["prompt"])
    } else if let called = StepWords.mcp(permission.toolName) {
      title = "Use \(called.tool) in \(called.server)?"
      detail = text(["reason", "description"])
    }

    self.title = StepWords.unmasked(title)
    self.detail = detail
    self.subject = input.isEmpty && subject == .none
      ? Self.raw(permission.argumentsJson, besides: permission.title) : subject
    self.fields = input.keys.filter { !taken.contains($0) }.sorted().map {
      Field(name: $0, value: StepWords.unmasked(Self.words(input[$0])))
    }
    self.commits = permission.push?.commits ?? []
    self.moreCommits = permission.push?.more ?? 0

    let narrow = permission.options.filter { $0.remembers != true }
    let allow = narrow.first { $0.effect == "allow" }
    let deny = narrow.first { $0.effect != "allow" }
    self.allow = allow
    self.deny = deny
    self.others = permission.options.filter { $0.id != allow?.id && $0.id != deny?.id }
  }

  /// A request that isn't an object of named values, shown as it was given.
  private static func raw(_ json: String, besides title: String) -> Subject {
    let text = StepWords.unmasked(json.trimmingCharacters(in: .whitespacesAndNewlines))
    return text.isEmpty || text == "{}" || text == title ? .none : .command(text)
  }
  private static func words(_ value: Any?) -> String {
    if let text = value as? String { return text }
    guard let value,
      let data = try? JSONSerialization.data(
        withJSONObject: value, options: [.fragmentsAllowed, .sortedKeys, .withoutEscapingSlashes])
    else { return "" }
    return String(decoding: data, as: UTF8.self)
  }
}

extension NessaPermission {
  /// What a `git push` would send, where the gateway could read it.
  public struct Push: Codable, Sendable, Equatable, Hashable {
    public struct Commit: Codable, Identifiable, Sendable, Equatable, Hashable {
      public let id: String
      public let title: String
      public init(id: String, title: String) {
        self.id = id
        self.title = title
      }
      public var short: String { String(id.prefix(7)) }
    }
    /// The remote's address, or its name where it has none.
    public let remote: String
    public let branch: String
    /// The branch the repository's work goes to in the end, which this push may leave alone.
    public var base: String? = nil
    public let commits: [Commit]
    /// How many more commits there are than `commits` lists.
    public let more: Int
    public init(remote: String, branch: String, base: String? = nil, commits: [Commit], more: Int = 0)
    {
      self.remote = remote
      self.branch = branch
      self.base = base
      self.commits = commits
      self.more = more
    }
    var title: String {
      let count = commits.count + more
      let what = count == 0 ? "Push" : count == 1 ? "Push 1 commit" : "Push \(count) commits"
      return "\(what) to \(remote.contains("github.com") ? "GitHub" : remote)?"
    }
    var detail: String {
      let to = "To the branch \(branch)."
      guard let base, base != branch else { return to }
      return to + " \(base.prefix(1).uppercased() + base.dropFirst()) is not touched."
    }
  }

  /// What happens by itself when nobody answers in time.
  public struct Deadline: Codable, Sendable, Equatable, Hashable {
    public let dueAtMs: Double
    public let effect: String
    public init(dueAtMs: Double, effect: String) {
      self.dueAtMs = dueAtMs
      self.effect = effect
    }
  }

  /// A page an agent asks to publish, as the gateway checked it.
  public struct Publish: Codable, Sendable, Equatable, Hashable {
    public let title: String
    public let version: Int
    /// `app` or `doc`.
    public let kind: String
    /// `public`, `link` or `private`.
    public let access: String
    /// People who open the app use it at the same time, on the same data.
    public let together: Bool
    /// The page it already is on the web, which this changes.
    public var pageId: String? = nil
    public var url: String? = nil
    /// That page is down now, and this puts it back up.
    public let takenDown: Bool
    public var note: String? = nil
    var words: String {
      let who =
        switch access {
        case "public": "Everyone"
        case "link": "Anyone with the link"
        default: "Only people you add"
        }
      let app = kind == "app"
      let reach = "\(who) can \(app ? "open" : "read") it" + (app && together ? " and use it together" : "")
      let page = url.map { "\(reach), at \($0)." } ?? "\(reach)."
      let place =
        pageId == nil
        ? page
        : (takenDown
          ? "The page is down now. Version \(version) puts it back up. "
          : "Version \(version) goes live. ") + page
      return note.map { place + "\n" + $0 } ?? place
    }
  }

  /// What one of Nessa's browser tools would read, open or do, as the gateway checked it.
  public struct Browser: Codable, Sendable, Equatable, Hashable {
    public let tool: String
    public var site: String? = nil
    public var sites: [String]? = nil
    public var url: String? = nil
    public var steps: [Step]? = nil
    /// The tabs it would see, by the words on them.
    public var tabs: [Tab]? = nil
    /// Tabs it would also see that aren't in `tabs`.
    public var tabsOmitted: Int? = nil
    public struct Tab: Codable, Sendable, Equatable, Hashable {
      public let title: String
      public let site: String
      /// A page names itself, so its site always stands beside its name.
      var words: String { title.isEmpty ? site : "\(StepWords.line(title)) (\(site))" }
    }
    public struct Step: Codable, Sendable, Equatable, Hashable {
      public let kind: String
      public var element: Int? = nil
      public var text: String? = nil
      public var omitted: Int? = nil
      public var key: String? = nil
      public var deltaY: Double? = nil
      var words: String {
        let place = element.map { " item \($0)" } ?? ""
        let said = (text ?? "") + (omitted.map { $0 > 0 ? "… (\($0) more characters)" : "" } ?? "")
        return switch kind {
        case "click": "Click" + place
        case "type": "Type “\(said)”" + (element == nil ? "" : " in" + place)
        case "select": "Choose “\(said)”" + (element == nil ? "" : " in" + place)
        case "press": "Press \(key ?? "a key")"
        case "scroll": (deltaY ?? 1) < 0 ? "Scroll up" : "Scroll down"
        case "waitForLoad": "Wait for the page"
        default: kind
        }
      }
    }
    var title: String {
      let place = site ?? url.flatMap { URL(string: $0)?.host() } ?? "this page"
      return switch tool {
      case "browser_tabs": "See your open tabs?"
      case "browser_navigate": "Open \(place)?"
      case "browser_act": "Do this on \(place)?"
      case "browser_screenshot": "Take a picture of \(place)?"
      default: "Read \(place)?"
      }
    }
    var detail: String? {
      if let url { return url }
      guard tool != "browser_tabs", let title = tabs?.first?.title, !title.isEmpty else { return nil }
      return StepWords.unmasked(StepWords.line(title))
    }
    /// What it would see or do, one a line.
    var lines: String? {
      var lines = (steps ?? []).map(\.words)
      if tool == "browser_tabs" {
        let tabs = tabs ?? []
        lines = tabs.map(\.words)
        lines += (sites ?? []).filter { site in !tabs.contains { $0.site == site } }
        if let more = tabsOmitted, more > 0 { lines.append("And \(more) more") }
      }
      return lines.isEmpty ? nil : lines.map(StepWords.unmasked).joined(separator: "\n")
    }
  }
}

extension NessaDecision {
  /// A decision an agent asks for, with choices of its own, rather than leave to run one tool.
  public static func asks(_ permission: NessaPermission) -> Bool {
    let input = StepWords.arguments(permission.argumentsJson)
    return input["question"] is String && input["choices"] is [Any]
  }
}
