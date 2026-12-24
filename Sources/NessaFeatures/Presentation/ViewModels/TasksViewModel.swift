import Foundation
import Observation

/// The connected gateway's tasks for every task screen: the list, a task's page and the new
/// task sheet share one copy, so a change made on one shows on the others at once.
@Observable
@MainActor public final class TasksViewModel {
  public enum Phase: Equatable {
    /// Not following yet.
    case idle
    /// Reading the first copy.
    case loading
    /// Following live changes.
    case live
    /// The feed ended; what is held may be out of date until it follows again.
    case offline(String)
    /// The connected Mac does not offer tasks to this phone: it needs a newer Nessa.
    case unsupported
  }

  public private(set) var board = NessaTaskBoard()
  public private(set) var phase: Phase = .idle
  /// Tasks read whole, by id.
  public private(set) var details: [String: NessaTaskDetail] = [:]
  public private(set) var detailErrors: [String: String] = [:]
  /// Comments shown before the gateway has taken them.
  public private(set) var sendingComments: Set<String> = []
  /// What the connected Mac lets this phone do; nothing until a connection has said.
  public private(set) var abilities: NessaTaskAbilities = []
  /// The last change that failed, in the person's words; cleared once shown.
  public var error: String?

  private let service: TasksService?
  @ObservationIgnored private var refreshing: Set<String> = []
  @ObservationIgnored private var unanswered: [String: NessaTask] = [:]
  @ObservationIgnored private var newID: () -> String
  /// The connection scope (account, Mac, way in) what is held belongs to.
  @ObservationIgnored private var scope: Int?
  /// Moves on with every scope; an answer from an older one is dropped.
  @ObservationIgnored private var epoch = 0

  public init(service: TasksService?, newID: @escaping () -> String = { UUID().uuidString }) {
    self.service = service
    self.newID = newID
  }

  /// The connected Mac offers tasks: the list and its entry points show only then.
  public var available: Bool { service != nil && abilities.contains(.follow) }

  /// Whether `task` can move to `status` from the phone, by the rules and by what the Mac offers.
  public func canMove(_ task: NessaTask, to status: NessaTaskStatus) -> Bool {
    guard let move = NessaTaskMove.between(task.status, status) else { return false }
    return abilities.allows(move)
  }

  // MARK: Following

  /// Follows tasks for one connection of `scope`. A new scope (another account, Mac or way in)
  /// drops everything held first; while disconnected nothing is followed.
  public func follow(scope: Int, connected: Bool) async {
    enter(scope: scope)
    guard connected else {
      markDisconnected(scope: scope)
      return
    }
    await watch()
  }

  /// Reads abilities and one snapshot of every project's tasks for `scope` without keeping a
  /// feed open: the follow stops as soon as its first tasks are in. Keeps counts shown
  /// outside Tasks right while Tasks isn't visible.
  public func refreshSnapshot(scope: Int, connected: Bool) async {
    enter(scope: scope)
    guard connected else {
      markDisconnected(scope: scope)
      return
    }
    guard let service else { return }
    let started = epoch
    let offered = await service.abilities()
    guard started == epoch, !Task.isCancelled else { return }
    abilities = offered
    guard offered.contains(.follow) else {
      phase = .unsupported
      return
    }
    if phase == .unsupported { phase = .idle }
    do {
      let feed = try await service.follow(projectID: nil)
      // Ending the iteration stops the follow on the Mac.
      Task { for try await _ in feed.changes {} }.cancel()
      guard started == epoch, !Task.isCancelled else { return }
      replaceBoard(with: feed.snapshot)
      // Read on a live connection: a "stopped" left from the last disconnect no longer holds.
      if case .offline = phase { phase = .idle }
    } catch {
      // Only counts ride on this read; the Tasks screen reports its own failures.
    }
  }

  /// Marks this gateway disconnected for `scope`, clearing abilities and moving an active feed
  /// phase to `.offline`.
  public func markDisconnected(scope: Int) {
    enter(scope: scope)
    abilities = []
    if phase == .loading || phase == .live { phase = .offline(TaskCopy.stopped) }
  }

  /// Drops everything held when `scope` is not the one it belongs to.
  public func enter(scope: Int) {
    guard scope != self.scope else { return }
    let first = self.scope == nil
    self.scope = scope
    guard !first else { return }
    epoch += 1
    board = NessaTaskBoard()
    details = [:]
    detailErrors = [:]
    sendingComments = []
    refreshing = []
    unanswered = [:]
    abilities = []
    error = nil
    phase = .idle
  }

  /// Reads every project's tasks and follows their changes until the feed ends. Run again on
  /// each new connection: a feed lives as long as the connection it was opened on.
  func watch() async {
    guard let service else { return }
    let started = epoch
    let offered = await service.abilities()
    guard started == epoch, !Task.isCancelled else { return }
    abilities = offered
    guard offered.contains(.follow) else {
      phase = .unsupported
      return
    }
    if board.isEmpty { phase = .loading }
    do {
      let feed = try await service.follow(projectID: nil)
      guard started == epoch else { return }
      hold(feed.snapshot)
      phase = .live
      for try await update in feed.changes {
        guard started == epoch else { return }
        switch update {
        case .whole(let tasks): hold(tasks)
        case .changed(let tasks): apply(tasks)
        }
      }
      // A feed ended by leaving (the screen, the connection's task) is not the Mac stopping.
      guard !Task.isCancelled, started == epoch else { return }
      phase = .offline(TaskCopy.stopped)
    } catch is CancellationError {
      if phase == .loading { phase = .idle }
    } catch {
      guard !Task.isCancelled, started == epoch else { return }
      if let refusal = error as? NessaTaskRefusal, refusal.reason == .unsupported {
        phase = .unsupported
      } else {
        phase = .offline(Self.message(error))
      }
    }
  }

  private func replaceBoard(with tasks: [NessaTask]) {
    board.replace(with: tasks)
    for (id, local) in unanswered {
      let isNew = id.hasPrefix(Self.standInPrefix)
      if isNew || board[id].map({ $0.changeSeq <= local.changeSeq }) == true { board.put(local) }
    }
  }

  /// Holds a fresh read of every task, and reads the open ones again.
  private func hold(_ tasks: [NessaTask]) {
    replaceBoard(with: tasks)
    for task in tasks where details[task.id] != nil {
      if let held = board[task.id] { details[task.id]?.task = held }
      refreshDetail(task)
    }
  }

  /// Applies one change frame, and reads again any open task whose timeline moved.
  func apply(_ changed: [NessaTask]) {
    board.apply(changed)
    for task in changed {
      guard let held = board[task.id], held.changeSeq == task.changeSeq else { continue }
      sync(task)
    }
  }

  /// Holds `task` on its open page, reading the page again when its timeline grew past what
  /// the page shows.
  private func sync(_ task: NessaTask) {
    guard let detail = details[task.id] else { return }
    let shown = detail.entries.filter { !sendingComments.contains($0.id) }.count
    // A page that holds only the newest entries can only tell that the count moved.
    let moved =
      detail.moreEntries ? detail.task.entryCount != task.entryCount : shown != task.entryCount
    details[task.id]?.task = task
    if moved { refreshDetail(task) }
  }

  // MARK: Reading

  public func counts(projectID: String?) -> [NessaTaskTab: Int] {
    board.counts(in: projectID)
  }

  public func groups(tab: NessaTaskTab, query: String, projectID: String?) -> [NessaTaskGroup] {
    board.groups(tab: tab, query: query, projectID: projectID)
  }

  public func task(_ id: String) -> NessaTask? { board[id] ?? details[id]?.task }

  /// Reads `id` whole, for its page.
  public func loadDetail(_ id: String) async {
    guard let service else { return }
    guard abilities.contains(.read) else {
      detailErrors[id] = TaskCopy.unsupported
      return
    }
    let started = epoch
    do {
      let detail = try await service.read(id)
      guard started == epoch else { return }
      store(detail)
      detailErrors[id] = nil
    } catch is CancellationError {
    } catch {
      guard started == epoch else { return }
      detailErrors[id] = Self.message(error)
    }
  }

  private func refreshDetail(_ task: NessaTask) {
    guard !refreshing.contains(task.id) else { return }
    refreshing.insert(task.id)
    Task {
      await loadDetail(task.id)
      refreshing.remove(task.id)
    }
  }

  /// Keeps a read, holding on to comments still being sent. A comment the read already holds
  /// (it was taken before its answer came back) is shown once, as the read has it.
  private func store(_ detail: NessaTaskDetail) {
    var detail = detail
    let held = details[detail.task.id]?.entries ?? []
    let heldIDs = Set(held.map(\.id))
    var arrived = detail.entries.filter { $0.isComment && !heldIDs.contains($0.id) }
    for entry in held where sendingComments.contains(entry.id) {
      // The stand-in stays "sending" until its answer, but no longer shows.
      if let index = arrived.firstIndex(where: {
        // The phone names its own author loosely; a person's comment with the same words is it.
        $0.author.kind == entry.author.kind && $0.content == entry.content
      }) {
        arrived.remove(at: index)
      } else {
        detail.entries.append(entry)
      }
    }
    let read = detail.task
    let listed = board[read.id]
    let known = max(read.changeSeq, listed?.changeSeq ?? 0)
    if let local = unanswered[read.id], local.changeSeq >= known {
      detail.task = local
    } else if let listed, listed.changeSeq > read.changeSeq {
      detail.task = listed
    } else {
      board.put(read)
    }
    details[detail.task.id] = detail
  }

  // MARK: Changing

  /// Moves the task, showing the new status at once and putting it back if the gateway refuses.
  public func setStatus(_ status: NessaTaskStatus, of id: String) async {
    guard let service, let before = task(id), before.status != status else { return }
    guard let move = NessaTaskMove.between(before.status, status) else {
      error = TaskCopy.sentence(.statusMove)
      return
    }
    guard abilities.allows(move) else {
      error = TaskCopy.unsupported
      return
    }
    let started = epoch
    var expected = before
    expected.status = status
    if status == .todo { expected.leadThreadID = nil }
    showUnanswered(expected)
    do {
      let moved = try await service.move(before, to: status)
      guard started == epoch else { return }
      answered(expected)
      settle(moved)
    } catch {
      guard started == epoch else { return }
      rollBack(to: before, from: expected)
      self.error = Self.message(error)
    }
  }

  public func setPriority(_ priority: NessaTaskPriority, of id: String) async {
    guard let service, let before = task(id), before.priority != priority else { return }
    guard abilities.contains(.setPriority) else {
      error = TaskCopy.unsupported
      return
    }
    let started = epoch
    var expected = before
    expected.priority = priority
    showUnanswered(expected)
    do {
      let changed = try await service.setPriority(priority, of: before)
      guard started == epoch else { return }
      answered(expected)
      settle(changed)
    } catch {
      guard started == epoch else { return }
      rollBack(to: before, from: expected)
      self.error = Self.message(error)
    }
  }

  /// Adds the task to the list at once, under a stand-in number, while the gateway makes it.
  /// Returns the task made, or nil when it was not.
  @discardableResult
  public func create(_ draft: NessaTaskDraft) async -> NessaTask? {
    guard let service, draft.canCreate else { return nil }
    guard abilities.contains(.create) else {
      error = TaskCopy.unsupported
      return nil
    }
    let started = epoch
    let now = Date().timeIntervalSince1970 * 1000
    let provisional = NessaTask(
      id: "\(Self.standInPrefix)\(newID())", number: 0, projectID: draft.projectID, title: draft.trimmedTitle,
      status: draft.status, priority: draft.priority, labels: draft.labels,
      createdBy: NessaTaskActor(kind: .person, id: "you"), createdAtMs: now, updatedAtMs: now)
    showUnanswered(provisional)
    do {
      let made = try await service.create(draft)
      guard started == epoch else { return nil }
      answered(provisional)
      board.remove(provisional.id)
      board.apply([made])
      return made
    } catch {
      guard started == epoch else { return nil }
      answered(provisional)
      board.remove(provisional.id)
      self.error = "“\(draft.trimmedTitle)” wasn't created. \(Self.message(error))"
      return nil
    }
  }

  /// Shows the comment in the timeline at once. False when the gateway refused it, so the
  /// composer can give the text back.
  @discardableResult
  public func comment(_ body: String, on id: String, author: NessaTaskActor) async -> Bool {
    let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let service, !text.isEmpty else { return false }
    guard abilities.contains(.comment) else {
      error = TaskCopy.unsupported
      return false
    }
    let started = epoch
    let entry = NessaTaskEntry(
      id: "\(Self.standInPrefix)\(newID())", atMs: Date().timeIntervalSince1970 * 1000, author: author,
      content: .comment(body: text, cut: false))
    sendingComments.insert(entry.id)
    details[id]?.entries.append(entry)
    do {
      let receipt = try await service.comment(text, on: id)
      guard started == epoch else { return true }
      sendingComments.remove(entry.id)
      let posted = NessaTaskEntry(
        id: receipt.entryID, atMs: receipt.atMs, author: author, content: entry.content)
      if details[id]?.entries.contains(where: { $0.id == receipt.entryID }) == true {
        // A read already brought it; the stand-in goes.
        details[id]?.entries.removeAll { $0.id == entry.id }
      } else if let index = details[id]?.entries.firstIndex(where: { $0.id == entry.id }) {
        details[id]?.entries[index] = posted
      }
      return true
    } catch {
      guard started == epoch else { return false }
      sendingComments.remove(entry.id)
      details[id]?.entries.removeAll { $0.id == entry.id }
      self.error = "Your comment wasn't posted. \(Self.message(error))"
      return false
    }
  }

  private static let standInPrefix = "pending-"

  private func showUnanswered(_ task: NessaTask) {
    unanswered[task.id] = task
    show(task)
  }

  private func answered(_ task: NessaTask) {
    if unanswered[task.id] == task { unanswered[task.id] = nil }
  }

  private func show(_ task: NessaTask) {
    board.put(task)
    details[task.id]?.task = task
  }

  /// Holds the gateway's answer unless a newer change frame already passed it.
  private func settle(_ task: NessaTask) {
    if let held = board[task.id], held.changeSeq > task.changeSeq { return }
    board.put(task)
    sync(task)
  }

  /// Puts `before` back, unless something newer than the stand-in arrived meanwhile.
  private func rollBack(to before: NessaTask, from expected: NessaTask) {
    answered(expected)
    if board[before.id] == nil, details[before.id]?.task == expected {
      details[before.id]?.task = before
    }
    guard board[before.id] == expected else { return }
    show(before)
  }

  static func message(_ error: any Error) -> String { TaskCopy.message(error) }
}
