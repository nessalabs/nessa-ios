import Foundation

public enum NessaTaskChange: Hashable, Sendable {
  case status(NessaTaskStatus)
  case priority(NessaTaskPriority)

  func applied(to task: NessaTask) -> NessaTask {
    var task = task
    switch self {
    case .status(let status):
      task.status = status
      if status == .todo { task.leadThreadID = nil }
    case .priority(let priority):
      task.priority = priority
    }
    return task
  }
}

public struct NessaTaskLedger: Sendable {
  private struct Waiting: Sendable {
    let number: Int
    let taskID: String
    let change: NessaTaskChange
  }

  private var listed = NessaTaskBoard()
  private var pages: [String: NessaTask] = [:]
  private var drafts: [String: NessaTask] = [:]
  private var waiting: [Waiting] = []
  private var lastNumber = 0

  public init() {}

  public var board: NessaTaskBoard {
    NessaTaskBoard(listed.tasks.values.map(expected) + drafts.values)
  }

  public func task(_ id: String) -> NessaTask? {
    if let draft = drafts[id] { return draft }
    let told = [listed[id], pages[id]].compactMap { $0 }
    return told.max { $0.changeSeq < $1.changeSeq }.map(expected)
  }

  public mutating func replace(with tasks: [NessaTask]) { listed.replace(with: tasks) }

  public mutating func apply(_ changed: [NessaTask]) -> [NessaTask] {
    listed.apply(changed)
    return changed.filter { listed[$0.id]?.changeSeq == $0.changeSeq }
  }

  public mutating func read(_ task: NessaTask) {
    pages[task.id] = task
    hold(task)
  }

  public mutating func begin(_ change: NessaTaskChange, on id: String) -> Int {
    lastNumber += 1
    waiting.append(Waiting(number: lastNumber, taskID: id, change: change))
    return lastNumber
  }

  public mutating func answer(_ number: Int, with task: NessaTask) {
    refuse(number)
    hold(task)
  }

  public mutating func refuse(_ number: Int) { waiting.removeAll { $0.number == number } }

  public mutating func draft(_ task: NessaTask) { drafts[task.id] = task }
  public mutating func dropDraft(_ id: String) { drafts[id] = nil }

  private mutating func hold(_ task: NessaTask) {
    if let known = listed[task.id], known.changeSeq > task.changeSeq { return }
    listed.put(task)
  }

  private func expected(_ task: NessaTask) -> NessaTask {
    waiting.filter { $0.taskID == task.id }.reduce(task) { $1.change.applied(to: $0) }
  }
}
