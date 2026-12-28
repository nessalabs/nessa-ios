import Foundation

/// The gateway's `issues.*` methods, which the phone shows as tasks. The vendored wire contract
/// predates them, so these shapes are checked here as they decode rather than by a schema.
extension NessaGatewayClient: NessaTaskGateway {
  /// Done and canceled tasks changed this recently are read with the open ones.
  static let closedTaskWindowMs: UInt64 = 30 * 24 * 60 * 60 * 1000

  /// The methods each ability needs; it is there only when the session advertises them all.
  static let taskMethods: [(NessaTaskAbilities, [String])] = [
    (.follow, ["issues.follow"]),
    (.read, ["issues.get"]),
    (.create, ["issues.create"]),
    (.setStatus, ["issues.setStatus"]),
    (.releaseLead, ["issues.setLead"]),
    (.setPriority, ["issues.update"]),
    (.comment, ["issues.addComment"]),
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
    guard advertisedMethods.contains("issues.follow") else {
      try requireLiveConnection()
      throw NessaTaskRefusal(code: "unadvertised_method")
    }
    let (updates, continuation) = AsyncThrowingStream<NessaTaskUpdate, Error>.makeStream(
      bufferingPolicy: .unbounded)
    let token = UUID().uuidString
    continuation.onTermination = leavingFollow(token)
    let now = UInt64(Date().timeIntervalSince1970 * 1000)
    let since = now > Self.closedTaskWindowMs ? now - Self.closedTaskWindowMs : 0
    do {
      try await openFollow(
        token, method: "issues.follow", params: .init(projectId: projectID, closedSince: since),
        reader: TaskFollowReader(continuation: continuation))
    } catch { throw Self.taskFailure(error) }
    let deadline = Task {
      do { try await Task.sleep(for: firstTasksWithin) } catch { return }
      leaveFollow(token, throwing: NessaGatewayError.timeout)
    }
    defer { deadline.cancel() }
    // The gateway tells everything it holds first; what changes after comes in the same stream.
    for try await update in updates {
      if case .whole(let tasks) = update { return NessaTaskFeed(snapshot: tasks, changes: updates) }
    }
    throw CancellationError()
  }

  public func readTask(_ id: String) async throws -> NessaTaskDetail {
    struct Read: Encodable { let issueId: String }
    struct Answer: Decodable {
      let issue: IssueDTO
      let entries: [Lossy<IssueEntryDTO>]
      let moreEntries: Bool
    }
    let answer: Answer = try await taskRequest("issues.get", params: Read(issueId: id))
    guard answer.issue.card.issueId == id else { throw NessaGatewayError.invalidFrame }
    return NessaTaskDetail(
      task: try answer.issue.card.known(), description: answer.issue.description ?? "",
      descriptionCut: answer.issue.descriptionCut ?? false,
      entries: answer.entries.compactMap { $0.value?.entry }.sorted { $0.atMs < $1.atMs },
      moreEntries: answer.moreEntries)
  }

  public func createTask(_ draft: NessaTaskDraft) async throws -> NessaTask {
    struct Create: Encodable {
      var requestId: String?
      let projectId: String
      let title: String
      let description: String?
      let priority: String?
      let labels: [String]?
    }
    let answer: IssueAnswer = try await taskAction(
      "issues.create",
      Create(
        projectId: draft.projectID, title: draft.trimmedTitle,
        description: draft.description.isEmpty ? nil : draft.description,
        priority: draft.priority == .none ? nil : draft.priority.rawValue,
        labels: draft.labels.isEmpty ? nil : draft.labels)
    ) { $0.requestId = $1 }
    return try answer.issue.card.known()
  }

  public func moveTask(_ task: NessaTask, by move: NessaTaskMove) async throws -> NessaTask {
    switch move {
    case .setStatus(let action):
      struct SetStatus: Encodable {
        let issueId: String
        let ifRevision: UInt64
        let action: String
      }
      let answer: IssueAnswer = try await taskRequest(
        "issues.setStatus",
        params: SetStatus(issueId: task.id, ifRevision: task.version, action: action.rawValue))
      return try answer.issue.card.known()
    case .releaseLead:
      // `sessionId: null` releases the lead; it has to be on the wire, not left out.
      struct Release: Encodable {
        let issueId: String
        let ifRevision: UInt64
        enum CodingKeys: String, CodingKey { case issueId, ifRevision, sessionId }
        func encode(to encoder: Encoder) throws {
          var values = encoder.container(keyedBy: CodingKeys.self)
          try values.encode(issueId, forKey: .issueId)
          try values.encode(ifRevision, forKey: .ifRevision)
          try values.encodeNil(forKey: .sessionId)
        }
      }
      let answer: IssueAnswer = try await taskRequest(
        "issues.setLead", params: Release(issueId: task.id, ifRevision: task.version))
      return try answer.issue.card.known()
    }
  }

  public func setPriority(_ priority: NessaTaskPriority, of task: NessaTask) async throws
    -> NessaTask
  {
    struct Update: Encodable {
      let issueId: String
      let ifRevision: UInt64
      let priority: String
    }
    let answer: IssueAnswer = try await taskRequest(
      "issues.update",
      params: Update(issueId: task.id, ifRevision: task.version, priority: priority.rawValue))
    return try answer.issue.card.known()
  }

  public func comment(_ body: String, on taskID: String) async throws -> NessaTaskCommentReceipt {
    struct Comment: Encodable {
      var requestId: String?
      let issueId: String
      let body: String
    }
    struct Ack: Decodable {
      let entryId: String
      let issueId: String
      let atMs: Double
    }
    let ack: Ack = try await taskAction(
      "issues.addComment", Comment(issueId: taskID, body: body)
    ) { $0.requestId = $1 }
    guard ack.issueId == taskID else { throw NessaGatewayError.invalidFrame }
    return NessaTaskCommentReceipt(entryID: ack.entryId, taskID: ack.issueId, atMs: ack.atMs)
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
    do { return try await productRequest(method, params: params) } catch {
      throw Self.taskFailure(error)
    }
  }
  /// The same for a request that makes something: `name` puts the request's id in it.
  private func taskAction<P: Encodable, R: Decodable>(
    _ method: String, _ words: P, name: (inout P, String) -> Void
  ) async throws -> R {
    guard advertisedMethods.contains(method) else {
      try requireLiveConnection()
      throw NessaTaskRefusal(code: "unadvertised_method")
    }
    do {
      return try await productAction(method, words: words) { id in
        var params = words
        name(&params, id)
        return params
      }
    } catch { throw Self.taskFailure(error) }
  }
  private static func taskFailure(_ error: any Error) -> any Error {
    if let refusal = error as? GatewayProductRejection { return NessaTaskRefusal(code: refusal.code) }
    if error is DecodingError { return NessaGatewayError.invalidFrame }
    if NativeProductLinkFailure.kind(error) == .unadvertisedMethod {
      return NessaTaskRefusal(code: "unadvertised_method")
    }
    return error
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
  let createdAtMs: Double
  let updatedAtMs: Double
  let revision: UInt64
  let changeSeq: UInt64
  let entryCount: Int
  struct Assignment: Decodable { let sessionId: String }

  /// The card as a task; nil when its status is one this build does not know. An unknown
  /// priority reads as none.
  var task: NessaTask? {
    guard let status = NessaTaskStatus(rawValue: status) else { return nil }
    return NessaTask(
      id: issueId, number: number, projectID: projectId, title: title, status: status,
      priority: NessaTaskPriority(rawValue: priority) ?? .none, labels: labels,
      leadThreadID: lead?.sessionId, createdBy: createdBy.actor, createdAtMs: createdAtMs,
      updatedAtMs: updatedAtMs, version: revision, changeSeq: changeSeq, entryCount: entryCount)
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
extension Lossy: Sendable where Value: Sendable {}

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
  let atMs: Double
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
    let sessionId: String?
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
          toLabels: event.toLabels ?? [], threadID: event.sessionId,
          childNumber: event.childNumber))
    default: return nil
    }
    return NessaTaskEntry(id: entryId, atMs: atMs, author: author.actor, content: content)
  }
}
