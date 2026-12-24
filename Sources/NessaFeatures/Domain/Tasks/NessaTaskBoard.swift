import Foundation

/// The list's tabs, as the desktop has them: what each holds is a set of statuses.
public enum NessaTaskTab: String, Sendable, CaseIterable, Hashable {
  case active, backlog, done, all

  public var statuses: [NessaTaskStatus] {
    switch self {
    case .active: [.working, .review, .todo]
    case .backlog: [.backlog]
    case .done: [.done, .canceled]
    case .all: [.working, .review, .todo, .backlog, .done, .canceled]
    }
  }

  public func holds(_ status: NessaTaskStatus) -> Bool { statuses.contains(status) }
}

/// One status's rows under its header.
public struct NessaTaskGroup: Hashable, Sendable, Identifiable {
  public var id: NessaTaskStatus { status }
  public let status: NessaTaskStatus
  public let tasks: [NessaTask]
}

/// The tasks one list holds, and how a tab and a search show them.
public struct NessaTaskBoard: Hashable, Sendable {
  public private(set) var tasks: [String: NessaTask] = [:]

  public init(_ tasks: [NessaTask] = []) {
    for task in tasks { self.tasks[task.id] = task }
  }

  public var isEmpty: Bool { tasks.isEmpty }
  public subscript(id: String) -> NessaTask? { tasks[id] }

  public mutating func replace(with snapshot: [NessaTask]) {
    let held = tasks
    self = NessaTaskBoard(
      snapshot.map { task in
        guard let known = held[task.id], known.changeSeq > task.changeSeq else { return task }
        return known
      })
  }

  /// Applies cards from a change frame: each replaces the one held only when it is newer.
  public mutating func apply(_ changed: [NessaTask]) {
    for task in changed {
      if let held = tasks[task.id], held.changeSeq >= task.changeSeq { continue }
      tasks[task.id] = task
    }
  }

  /// Holds `task` as the gateway answered a change to it, or as the phone expects it to be.
  public mutating func put(_ task: NessaTask) { tasks[task.id] = task }
  public mutating func remove(_ id: String) { tasks.removeValue(forKey: id) }

  /// How many tasks each tab holds, before any search.
  public func counts(in projectID: String? = nil) -> [NessaTaskTab: Int] {
    var counts = Dictionary(uniqueKeysWithValues: NessaTaskTab.allCases.map { ($0, 0) })
    for task in tasks.values where projectID == nil || task.projectID == projectID {
      for tab in NessaTaskTab.allCases where tab.holds(task.status) { counts[tab, default: 0] += 1 }
    }
    return counts
  }

  /// The tab's rows grouped by status in the tab's order, each group newest first, filtered
  /// by every word of `query` against the title, the labels and `#n`.
  public func groups(tab: NessaTaskTab, query: String = "", projectID: String? = nil)
    -> [NessaTaskGroup]
  {
    let words = Self.words(query)
    var byStatus: [NessaTaskStatus: [NessaTask]] = [:]
    for task in tasks.values
    where tab.holds(task.status) && (projectID == nil || task.projectID == projectID)
      && Self.matches(task, words: words)
    {
      byStatus[task.status, default: []].append(task)
    }
    return tab.statuses.compactMap { status in
      guard let held = byStatus[status], !held.isEmpty else { return nil }
      let sorted = held.sorted {
        $0.updatedAtMs != $1.updatedAtMs ? $0.updatedAtMs > $1.updatedAtMs : $0.number > $1.number
      }
      return NessaTaskGroup(status: status, tasks: sorted)
    }
  }

  public static func matches(_ task: NessaTask, query: String) -> Bool {
    matches(task, words: words(query))
  }

  private static func words(_ query: String) -> [String] {
    query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
  }

  private static func matches(_ task: NessaTask, words: [String]) -> Bool {
    guard !words.isEmpty else { return true }
    let text = "\(task.title) \(task.labels.joined(separator: " ")) #\(task.number)".lowercased()
    return words.allSatisfy { word in
      // A bare number finds its task as `#n` does.
      text.contains(word) || (Int(word) != nil && text.contains("#\(word)"))
    }
  }
}

/// How a task moves from one status to another, by the gateway's rules.
public enum NessaTaskMove: Hashable, Sendable {
  public enum Action: String, Sendable { case close, cancel, reopen, park, unpark }
  /// `issue.setStatus` with this action.
  case setStatus(Action)
  /// Release the lead, which sends work in progress back to To do.
  case releaseLead

  /// The move from `from` to `to`, or nil when the person cannot make it from the phone: a
  /// lead moves work into Working and Review, nothing moves onto itself, and only open work
  /// is canceled.
  public static func between(_ from: NessaTaskStatus, _ to: NessaTaskStatus) -> NessaTaskMove? {
    guard from != to else { return nil }
    switch to {
    case .review, .working: return nil
    case .canceled: return from.isOpen ? .setStatus(.cancel) : nil
    case .done: return from.isOpen ? .setStatus(.close) : nil
    case .todo:
      switch from {
      case .backlog: return .setStatus(.unpark)
      case .working, .review: return .releaseLead
      case .done, .canceled: return .setStatus(.reopen)
      case .todo: return nil
      }
    case .backlog: return from == .todo ? .setStatus(.park) : nil
    }
  }
}

/// Which of a task's timeline entries its page shows: only what people and agents wrote, or
/// every change as well. Comments first, so the conversation isn't buried under changes.
public enum NessaTaskActivityFilter: String, Sendable, CaseIterable, Hashable {
  case comments, all

  public static let initial: NessaTaskActivityFilter = .comments

  /// The entries this filter keeps, in their order.
  public func entries(_ entries: [NessaTaskEntry]) -> [NessaTaskEntry] {
    switch self {
    case .comments: entries.filter(\.isComment)
    case .all: entries
    }
  }
}
