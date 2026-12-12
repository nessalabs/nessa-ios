import Foundation

/// The gateway's `issue.*` methods, which the phone shows as tasks. The vendored wire contract
/// predates them, so these shapes are checked here as they decode rather than by a schema.
extension NessaGatewayClient: NessaTaskGateway {
  /// Done and canceled tasks changed this recently are read with the open ones.
  static let closedTaskWindowMs: UInt64 = 30 * 24 * 60 * 60 * 1000

  /// The methods each ability needs; it is there only when the session advertises them all.
  static let taskMethods: [(NessaTaskAbilities, [String])] = [
    (.follow, ["issue.subscribe", "issue.page"]),
    (.read, ["issue.read"]),
    (.create, ["issue.create"]),
    (.setStatus, ["issue.setStatus"]),
    (.releaseLead, ["issue.handOff"]),
    (.setPriority, ["issue.update"]),
    (.comment, ["issue.comment"]),
  ]

  static func taskAbilities(advertised methods: Set<String>) -> NessaTaskAbilities {
    var abilities: NessaTaskAbilities = []
    for (ability, needed) in taskMethods where needed.allSatisfy(methods.contains) {
      abilities.insert(ability)
    }
    return abilities
  }

  public func taskAbilities() async -> NessaTaskAbilities {
    Self.taskAbilities(advertised: advertisedMethods)
  }

  public func followTasks(in projectID: String?) async throws -> NessaTaskFeed {
    struct Subscribe: Encodable { let projectId: String? }
    struct Subscribed: Decodable { let subscriptionId: String }
    let (changes, continuation) = AsyncThrowingStream<[NessaTask], Error>.makeStream(
      bufferingPolicy: .unbounded)
    // The subscribe runs to its answer even if the caller is cancelled meanwhile, so a
    // subscription the Mac opened always has an id here to close.
    let subscribed: Subscribed = try await Task {
      try await self.taskRequest("issue.subscribe", params: Subscribe(projectId: projectID))
    }.value
    let id = subscribed.subscriptionId
    guard !id.isEmpty, id.utf8.count <= 128 else { throw NessaGatewayError.invalidFrame }
    let generation = currentConnectionGeneration
    taskFeeds.register(id, continuation: continuation)
    continuation.onTermination = { [weak self] _ in
      Task { await self?.stopTaskFeed(id, generation: generation) }
    }
    guard !Task.isCancelled else {
      // Finishing ends the feed, which unsubscribes on the Mac.
      continuation.finish()
      throw CancellationError()
    }
    do {
      let snapshot = try await pageTasks(subscriptionID: id)
      return NessaTaskFeed(snapshot: snapshot, changes: changes)
    } catch {
      continuation.finish()
      throw error
    }
  }

  private func pageTasks(subscriptionID: String) async throws -> [NessaTask] {
    struct Cursor: Codable { let number: Int }
    struct Page: Encodable {
      let subscriptionId: String
      let cursor: Cursor?
      let closedSince: UInt64
    }
    struct Paged: Decodable {
      let issues: [Lossy<IssueCardDTO>]
      let complete: Bool
      let cursor: Cursor?
    }
    let now = UInt64(Date().timeIntervalSince1970 * 1000)
    let since = now > Self.closedTaskWindowMs ? now - Self.closedTaskWindowMs : 0
    var tasks: [NessaTask] = []
    var cursor: Cursor?
    var seen: Set<Int> = []
    repeat {
      let page: Paged = try await taskRequest(
        "issue.page", params: Page(subscriptionId: subscriptionID, cursor: cursor, closedSince: since))
      tasks += page.issues.tasks
      if page.complete { return tasks }
      // An unfinished page names where to go on, and never the same place twice.
      guard let next = page.cursor, seen.insert(next.number).inserted else {
        throw NessaGatewayError.invalidFrame
      }
      cursor = next
    } while true
  }

  /// Ends a feed the app let go of. A feed of a connection already replaced ended with it, and
  /// its id means nothing to the new one.
  private func stopTaskFeed(_ id: String, generation: Int) async {
    guard generation == currentConnectionGeneration else { return }
    taskFeeds.remove(id)
    struct Stop: Encodable { let subscriptionId: String }
    struct Stopped: Decodable {}
    let _: Stopped? = try? await taskRequest("issue.unsubscribe", params: Stop(subscriptionId: id))
  }

  public func readTask(_ id: String) async throws -> NessaTaskDetail {
    struct Read: Encodable { let issue: String }
    struct Answer: Decodable {
      let issue: IssueDTO
      let entries: [Lossy<IssueEntryDTO>]
      let moreEntries: Bool
    }
    let answer: Answer = try await taskRequest("issue.read", params: Read(issue: id))
    guard answer.issue.card.issueId == id else { throw NessaGatewayError.invalidFrame }
    return NessaTaskDetail(
      task: try answer.issue.card.known(), description: answer.issue.description ?? "",
      descriptionCut: answer.issue.descriptionCut ?? false,
      entries: answer.entries.compactMap { $0.value?.entry }.sorted { $0.atMs < $1.atMs },
      moreEntries: answer.moreEntries)
  }

  public func createTask(_ draft: NessaTaskDraft) async throws -> NessaTask {
    struct Create: Encodable {
      let projectId: String
      let title: String
      let description: String?
      let priority: String?
      let labels: [String]?
    }
    let answer: IssueAnswer = try await taskRequest(
      "issue.create",
      params: Create(
        projectId: draft.projectID, title: draft.trimmedTitle,
        description: draft.description.isEmpty ? nil : draft.description,
        priority: draft.priority == .none ? nil : draft.priority.rawValue,
        labels: draft.labels.isEmpty ? nil : draft.labels))
    return try answer.issue.card.known()
  }

  public func moveTask(_ task: NessaTask, by move: NessaTaskMove) async throws -> NessaTask {
    switch move {
    case .setStatus(let action):
      struct SetStatus: Encodable {
        let issue: String
        let version: UInt64
        let action: String
      }
      let answer: IssueAnswer = try await taskRequest(
        "issue.setStatus",
        params: SetStatus(issue: task.id, version: task.version, action: action.rawValue))
      return try answer.issue.card.known()
    case .releaseLead:
      // `threadId: null` releases the lead; it has to be on the wire, not left out.
      struct Release: Encodable {
        let issue: String
        let version: UInt64
        enum CodingKeys: String, CodingKey { case issue, version, threadId }
        func encode(to encoder: Encoder) throws {
          var values = encoder.container(keyedBy: CodingKeys.self)
          try values.encode(issue, forKey: .issue)
          try values.encode(version, forKey: .version)
          try values.encodeNil(forKey: .threadId)
        }
      }
      let answer: IssueAnswer = try await taskRequest(
        "issue.handOff", params: Release(issue: task.id, version: task.version))
      return try answer.issue.card.known()
    }
  }

  public func setPriority(_ priority: NessaTaskPriority, of task: NessaTask) async throws
    -> NessaTask
  {
    struct Update: Encodable {
      let issue: String
      let version: UInt64
      let priority: String
    }
    let answer: IssueAnswer = try await taskRequest(
      "issue.update",
      params: Update(issue: task.id, version: task.version, priority: priority.rawValue))
    return try answer.issue.card.known()
  }

  public func comment(_ body: String, on taskID: String) async throws -> NessaTaskCommentReceipt {
    struct Comment: Encodable {
      let issue: String
      let body: String
    }
    struct Ack: Decodable {
      let entryId: String
      let issueId: String
      let at: Double
    }
    let ack: Ack = try await taskRequest("issue.comment", params: Comment(issue: taskID, body: body))
    guard ack.issueId == taskID else { throw NessaGatewayError.invalidFrame }
    return NessaTaskCommentReceipt(entryID: ack.entryId, taskID: ack.issueId, atMs: ack.at)
  }

  /// A task request on the live connection, its refusal kept as the domain's.
  /// A method the session did not advertise is not sent: an older Mac does not keep tasks, and
  /// says so rather than refusing.
  private func taskRequest<P: Encodable, R: Decodable>(_ method: String, params: P) async throws
    -> R
  {
    guard advertisedMethods.contains(method) else {
      try requireLiveConnection()
      throw NessaTaskRefusal(code: "unadvertised_method")
    }
    do {
      return try await productRequest(method, params: params)
    } catch let refusal as GatewayProductRejection {
      throw NessaTaskRefusal(code: refusal.code)
    } catch is DecodingError {
      throw NessaGatewayError.invalidFrame
    } catch {
      if NativeProductLinkFailure.kind(error) == .unadvertisedMethod {
        throw NessaTaskRefusal(code: "unadvertised_method")
      }
      throw error
    }
  }
}

private struct IssueAnswer: Decodable { let issue: IssueDTO }

/// One `IssueCard`, or the card fields of an `Issue`.
struct IssueCardDTO: Decodable {
  let issueId: String
  let number: Int
  let projectId: String
  let title: String
  /// Kept as sent: a status a newer gateway adds leaves the card out, not the list.
  let status: String
  let priority: String
  let labels: [String]
  let lead: Assignment?
  let createdBy: ActorDTO
  let createdAt: Double
  let updatedAt: Double
  let version: UInt64
  let changeSeq: UInt64
  let entryCount: Int
  struct Assignment: Decodable { let threadId: String }

  /// The card as a task; nil when its status is one this build does not know. An unknown
  /// priority reads as none.
  var task: NessaTask? {
    guard let status = NessaTaskStatus(rawValue: status) else { return nil }
    return NessaTask(
      id: issueId, number: number, projectID: projectId, title: title, status: status,
      priority: NessaTaskPriority(rawValue: priority) ?? .none, labels: labels,
      leadThreadID: lead?.threadId, createdBy: createdBy.actor, createdAtMs: createdAt,
      updatedAtMs: updatedAt, version: version, changeSeq: changeSeq, entryCount: entryCount)
  }

  /// The task one answer is about, which has to be one this build can show.
  func known() throws -> NessaTask {
    guard let task else { throw NessaTaskRefusal(code: "issue_unknown_status") }
    return task
  }
}

/// One element of a list, left out rather than failing the list when it does not decode.
struct Lossy<Value: Decodable>: Decodable {
  let value: Value?
  init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
}

extension Array where Element == Lossy<IssueCardDTO> {
  /// The cards this build can show.
  var tasks: [NessaTask] { compactMap { $0.value?.task } }
}

/// One `Issue`: its card and its description.
struct IssueDTO: Decodable {
  let card: IssueCardDTO
  let description: String?
  let descriptionCut: Bool?
  private enum CodingKeys: String, CodingKey { case description, descriptionCut }
  init(from decoder: Decoder) throws {
    card = try IssueCardDTO(from: decoder)
    let values = try decoder.container(keyedBy: CodingKeys.self)
    description = try values.decodeIfPresent(String.self, forKey: .description)
    descriptionCut = try values.decodeIfPresent(Bool.self, forKey: .descriptionCut)
  }
}

struct ActorDTO: Decodable {
  let kind: String
  let id: String
  var actor: NessaTaskActor {
    NessaTaskActor(kind: NessaTaskActor.Kind(rawValue: kind) ?? .other, id: id)
  }
}

/// One `IssueEntry`. An event of a kind this build does not know is left out, not refused.
struct IssueEntryDTO: Decodable {
  let entryId: String
  let at: Double
  let author: ActorDTO
  let kind: String
  let body: String?
  let bodyCut: Bool?
  let event: EventDTO?

  struct EventDTO: Decodable {
    let change: String
    let from: String?
    let to: String?
    let toLabels: [String]?
    let threadId: String?
    let reference: String?
    let childNumber: Int?
    let opened: Opened?
    struct Opened: Decodable { let status: String }
  }

  var entry: NessaTaskEntry? {
    let content: NessaTaskEntry.Content
    switch kind {
    case "comment":
      guard let body else { return nil }
      content = .comment(body: body, cut: bodyCut ?? false)
    case "event":
      guard let event, let change = NessaTaskEvent.Change(rawValue: event.change) else { return nil }
      let linked = change == .linked || change == .unlinked
      content = .event(
        NessaTaskEvent(
          change: change,
          from: change == .unlinked ? event.reference : event.from,
          to: change == .opened ? event.opened?.status : linked ? event.reference : event.to,
          toLabels: event.toLabels ?? [], threadID: event.threadId,
          childNumber: event.childNumber))
    default: return nil
    }
    return NessaTaskEntry(id: entryId, atMs: at, author: author.actor, content: content)
  }
}
