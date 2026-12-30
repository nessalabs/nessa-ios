import Foundation

/// In-memory tasks for development builds and previews: a few projects' worth of work in every
/// status, with descriptions and timelines, answering changes as the gateway would.
public actor MockTaskGateway: NessaTaskGateway {
  private var tasks: [String: NessaTask] = [:]
  private var texts: [String: (description: String, entries: [NessaTaskEntry])] = [:]
  private var feeds: [UUID: (projectID: String?, continuation: AsyncThrowingStream<NessaTaskUpdate, Error>.Continuation)] = [:]
  private var sequence: UInt64 = 0
  private var nextNumber = 220
  /// The person using the phone, as the fixture's timelines name them.
  static let owner = NessaTaskActor(kind: .person, id: "owner")
  /// The fixture's chat of that number, which leads the work handed to it.
  private static func chat(_ number: Int) -> String {
    String(format: "00000000-0000-4000-8000-%012d", number)
  }
  static let helper = "00000000-0000-4000-8000-000000000002"

  /// Development keeps every task method.
  public func taskAbilities() -> NessaTaskAbilities { .all }

  public init(now: Date = .now) {
    let base = now.timeIntervalSince1970 * 1000
    func ago(_ minutes: Double) -> Double { base - minutes * 60_000 }
    for seed in Self.fixture {
      let lead = NessaTaskActor(kind: .thread, id: Self.chat(seed.chat))
      sequence += 1
      let id = String(format: "iss_%032x", seed.number)
      let task = NessaTask(
        id: id, number: seed.number, projectID: seed.project, title: seed.title,
        status: seed.status, priority: seed.priority, labels: seed.labels,
        leadThreadID: seed.led ? lead.id : nil, createdBy: Self.owner,
        createdAtMs: ago(seed.age * 3), updatedAtMs: ago(seed.age), version: 1,
        changeSeq: sequence, entryCount: 0)
      var entries = [
        NessaTaskEntry(
          id: "ent_\(id.dropFirst(4))", atMs: task.createdAtMs, author: Self.owner,
          content: .event(NessaTaskEvent(change: .opened, to: NessaTaskStatus.todo.rawValue)))
      ]
      if seed.led {
        entries.append(
          NessaTaskEntry(
            id: "ent_\(id.dropFirst(4))h", atMs: ago(seed.age * 2), author: Self.owner,
            content: .event(NessaTaskEvent(change: .handedTo, threadID: lead.id))))
      }
      if seed.status != .todo && seed.status != .backlog {
        entries.append(
          NessaTaskEntry(
            id: "ent_\(id.dropFirst(4))s", atMs: ago(seed.age * 1.5),
            author: seed.led ? lead : Self.owner,
            content: .event(NessaTaskEvent(change: .statusChanged, to: seed.status.rawValue))))
      }
      for (index, comment) in seed.comments.enumerated() {
        entries.append(
          NessaTaskEntry(
            id: "ent_\(id.dropFirst(4))c\(index)", atMs: ago(seed.age * (1 - Double(index + 1) * 0.2)),
            author: comment.agent ? lead : Self.owner, content: .comment(body: comment.text, cut: false)))
      }
      var counted = task
      counted.entryCount = entries.count
      tasks[id] = counted
      texts[id] = (seed.description, entries)
    }
  }

  public func followTasks(in projectID: String?) -> NessaTaskFeed {
    let token = UUID()
    let (stream, continuation) = AsyncThrowingStream<NessaTaskUpdate, Error>.makeStream(
      bufferingPolicy: .unbounded)
    continuation.onTermination = { [weak self] _ in Task { await self?.stop(token) } }
    feeds[token] = (projectID, continuation)
    let snapshot = tasks.values.filter { projectID == nil || $0.projectID == projectID }
    return NessaTaskFeed(snapshot: Array(snapshot), changes: stream)
  }
  private func stop(_ token: UUID) { feeds.removeValue(forKey: token) }

  public func readTask(_ id: String) throws -> NessaTaskDetail {
    guard let task = tasks[id], let text = texts[id] else {
      throw NessaTaskRefusal(code: "issue_not_found")
    }
    return NessaTaskDetail(task: task, description: text.description, entries: text.entries)
  }

  public func createTask(_ draft: NessaTaskDraft) -> NessaTask {
    nextNumber += 1
    let now = Date().timeIntervalSince1970 * 1000
    let id = String(format: "iss_%032x", nextNumber)
    let task = NessaTask(
      id: id, number: nextNumber, projectID: draft.projectID, title: draft.trimmedTitle,
      status: .todo, priority: draft.priority, labels: draft.labels, createdBy: Self.owner,
      createdAtMs: now, updatedAtMs: now, version: 1, changeSeq: 0, entryCount: 1)
    texts[id] = (
      draft.description,
      [
        NessaTaskEntry(
          id: "ent_\(id.dropFirst(4))", atMs: now, author: Self.owner,
          content: .event(NessaTaskEvent(change: .opened, to: NessaTaskStatus.todo.rawValue)))
      ]
    )
    return publish(task)
  }

  public func moveTask(_ task: NessaTask, by move: NessaTaskMove) throws -> NessaTask {
    var held = try current(task)
    let status: NessaTaskStatus
    switch move {
    case .setStatus(.close): status = .done
    case .setStatus(.cancel): status = .canceled
    case .setStatus(.park): status = .backlog
    case .setStatus(.unpark), .setStatus(.reopen), .releaseLead:
      status = .todo
      held.leadThreadID = nil
    }
    record(held.id, .event(NessaTaskEvent(change: .statusChanged, from: held.status.rawValue, to: status.rawValue)))
    held.status = status
    return publish(held)
  }

  public func setPriority(_ priority: NessaTaskPriority, of task: NessaTask) throws -> NessaTask {
    var held = try current(task)
    record(held.id, .event(NessaTaskEvent(change: .priorityChanged, from: held.priority.rawValue, to: priority.rawValue)))
    held.priority = priority
    return publish(held)
  }

  public func comment(_ body: String, on taskID: String) throws -> NessaTaskCommentReceipt {
    guard tasks[taskID] != nil else { throw NessaTaskRefusal(code: "issue_not_found") }
    let entry = record(taskID, .comment(body: body, cut: false))
    if let task = tasks[taskID] { _ = publish(task) }
    return NessaTaskCommentReceipt(entryID: entry.id, taskID: taskID, atMs: entry.atMs)
  }

  /// The held task, refusing a change made against an older version of it.
  private func current(_ task: NessaTask) throws -> NessaTask {
    guard let held = tasks[task.id] else { throw NessaTaskRefusal(code: "issue_not_found") }
    guard held.version == task.version else { throw NessaTaskRefusal(code: "revision_moved") }
    return held
  }

  @discardableResult
  private func record(_ id: String, _ content: NessaTaskEntry.Content) -> NessaTaskEntry {
    let entry = NessaTaskEntry(
      id: "ent_\(UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: ""))",
      atMs: Date().timeIntervalSince1970 * 1000, author: Self.owner, content: content)
    texts[id]?.entries.append(entry)
    tasks[id]?.entryCount += 1
    return entry
  }

  /// Stores `task` as a new revision and sends it to every feed that follows its project.
  private func publish(_ task: NessaTask) -> NessaTask {
    sequence += 1
    var next = task
    next.version = (tasks[task.id]?.version ?? 0) + 1
    next.changeSeq = sequence
    next.updatedAtMs = Date().timeIntervalSince1970 * 1000
    next.entryCount = tasks[task.id]?.entryCount ?? task.entryCount
    tasks[task.id] = next
    for feed in feeds.values where feed.projectID == nil || feed.projectID == task.projectID {
      feed.continuation.yield(.changed([next]))
    }
    return next
  }

  private struct Seed {
    let number: Int
    let project: String
    let title: String
    let status: NessaTaskStatus
    let priority: NessaTaskPriority
    var labels: [String] = []
    var led = false
    /// The chat that leads it, where one does.
    var chat = 1
    /// Minutes since it last changed.
    let age: Double
    var description = ""
    var comments: [(text: String, agent: Bool)] = []
  }

  private static let fixture: [Seed] = [
    Seed(
      number: 211, project: NessaChannel.defaultID, title: "Phone sign-in with Nessa Cloud",
      status: .working, priority: .urgent, labels: ["pairing"], led: true, chat: 2, age: 120,
      description: """
        A phone signed in to the same Nessa account finds the Mac and asks to connect. The \
        owner approves it once on the Mac, and after that they reconnect on their own.

        ### Scope

        - [x] Device directory at `devices.nessa.page`
        - [x] Allow dialog and in-app notice on the Mac
        - [ ] System notice while the window is closed

        Pairing by code stays available for Macs that aren't signed in.
        """,
      comments: [
        ("Merge once the local reviews pass. CI on main is red right now, so don't wait for it.", false),
        ("Review passed. `pairing.waiting` now retries, and the audit is written before the record is saved.", true),
      ]),
    Seed(
      number: 215, project: NessaChannel.defaultID, title: "Drop the repeated Tasks header",
      status: .working, priority: .medium, led: true, chat: 3, age: 300,
      description: "The Tasks page repeats its title under the bar. Keep the bar's title only."),
    Seed(
      number: 209, project: NessaChannel.defaultID, title: "Settings redesign on iOS",
      status: .review, priority: .high, labels: ["design"], led: true, age: 45,
      description: "Settings around the account and its devices, in compact grouped cards.",
      comments: [("Screenshots are in the PR. Ready for a look.", true)]),
    Seed(
      number: 216, project: NessaChannel.defaultID, title: "Tasks view on the phone",
      status: .todo, priority: .high, age: 30,
      description: """
        Show the Mac's tasks on the phone: a dense list by status, a task's page with its \
        activity, and a quick way to add one.
        """),
    Seed(
      number: 217, project: NessaChannel.defaultID, title: "Follow-ups from the #2155 review",
      status: .todo, priority: .medium, age: 600),
    Seed(
      number: 204, project: "ch_aaaaaaaaaa", title: "Fix the dripping kitchen tap",
      status: .todo, priority: .low, labels: ["repairs"], age: 900,
      description: "Washer or cartridge? Check the model number under the sink first."),
    Seed(
      number: 206, project: "ch_aaaaaaaaaa", title: "Compare broadband plans",
      status: .backlog, priority: .none, age: 4_000),
    Seed(
      number: 207, project: "ch_aaaaaaaaaa", title: "Plant the spring bulbs",
      status: .backlog, priority: .low, labels: ["garden"], age: 8_000),
    Seed(
      number: 202, project: "ch_bbbbbbbbbb", title: "Book flights to Lisbon",
      status: .done, priority: .high, labels: ["trip"], led: true, age: 2_880,
      description: "Direct if under €250 each; otherwise via Madrid.",
      comments: [("Booked TP1351 on the 14th, back on the 21st. Confirmation is in Files.", true)]),
    Seed(
      number: 203, project: "ch_bbbbbbbbbb", title: "Renew passport",
      status: .backlog, priority: .urgent, age: 1_440),
    Seed(
      number: 199, project: "ch_bbbbbbbbbb", title: "Find a hotel near Alfama",
      status: .canceled, priority: .none, age: 5_000),
    Seed(
      number: 201, project: NessaChannel.defaultID, title: "Native relay reconnect after sleep",
      status: .done, priority: .high, labels: ["relay"], led: true, age: 3_000),
  ]
}
