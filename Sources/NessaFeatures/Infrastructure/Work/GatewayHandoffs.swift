import Foundation

/// `handovers.*` of one connection. The vendored wire contract predates these calls, so their
/// answers are checked here as they decode.
struct GatewayHandoffs: HandoffsGateway {
  let client: NessaGatewayClient

  func handoffs() async throws -> HandoffList {
    async let asks: HandoffOffersDTO = client.workRequest("handovers.listAsks", params: Nothing())
    let held: HandoffsDTO = try await client.workRequest("handovers.list", params: Nothing())
    let offers = try await asks
    return HandoffList(
      items: offers.items.map(\.handoff) + held.items.compactMap(\.handoff),
      trouble: offers.trouble
        ?? (offers.complete ? nil : "There are more. Answer some of these to see them."))
  }

  func changes() async -> AsyncStream<Void> {
    let events = await client.events("handovers.listChanged")
    let (stream, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    let hearing = Task {
      for await _ in events { continuation.yield() }
      continuation.finish()
    }
    continuation.onTermination = { _ in hearing.cancel() }
    return stream
  }

  func accept(_ id: String, into project: String?) async throws -> HandoffOutcome {
    struct Ask: Encodable, Sendable {
      var requestId = ""
      let invitationId: String
      let projectId: String?
      enum CodingKeys: CodingKey { case requestId, invitationId, projectId }
      func encode(to encoder: any Encoder) throws {
        var ask = encoder.container(keyedBy: CodingKeys.self)
        try ask.encode(requestId, forKey: .requestId)
        try ask.encode(invitationId, forKey: .invitationId)
        // No project is said, not left out.
        try ask.encode(projectId, forKey: .projectId)
      }
    }
    return try await settle(
      "handovers.accept", Ask(invitationId: id, projectId: project)) { $0.requestId = $1 }
  }
  func decline(_ id: String) async throws -> HandoffOutcome {
    struct Ask: Encodable, Sendable {
      var requestId = ""
      let invitationId: String
    }
    return try await settle("handovers.decline", Ask(invitationId: id)) { $0.requestId = $1 }
  }
  func start(chat: String, to person: String) async throws -> HandoffOutcome {
    struct Ask: Encodable, Sendable {
      var requestId = ""
      let sessionId: String
      let username: String
    }
    return try await settle(
      "handovers.start", Ask(sessionId: chat, username: person)) { $0.requestId = $1 }
  }
  func end(chat: String, by wish: HandoffWish) async throws -> HandoffOutcome {
    struct Ask: Encodable, Sendable {
      var requestId = ""
      let sessionId: String
      let wish: String
    }
    return try await settle(
      "handovers.end", Ask(sessionId: chat, wish: wish.rawValue)) { $0.requestId = $1 }
  }

  private func settle<P: Encodable & Sendable>(
    _ method: String, _ words: P, name: @Sendable (inout P, String) -> Void
  ) async throws -> HandoffOutcome {
    let answer: HandoffOutcomeDTO = try await client.workAction(method, words, name: name)
    return HandoffOutcome(chat: answer.handover?.sessionId, stays: answer.stays)
  }
  private struct Nothing: Encodable, Sendable {}
}

struct HandoffsDTO: Decodable, Sendable {
  struct Item: Decodable, Sendable {
    let sessionId: String
    let side: String
    let stage: String
    let username: String
    let trouble: String?
    let told: String?

    /// `nil` for a side or stage only a newer gateway knows, which this build can't word.
    var handoff: Handoff? {
      guard let side = Handoff.Side(rawValue: side), let stage = Handoff.Stage(rawValue: stage)
      else { return nil }
      return Handoff(
        id: sessionId, side: side, stage: stage, person: username, chat: sessionId,
        note: trouble ?? told, stuck: trouble != nil)
    }
  }
  let items: [Item]
}

struct HandoffOffersDTO: Decodable, Sendable {
  struct Item: Decodable, Sendable {
    let invitationId: String
    let username: String
    let title: String?
    let bytes: Int
    let askedAtMs: Double

    var handoff: Handoff {
      Handoff(
        id: invitationId, offered: true, side: .received, stage: .asked, person: username,
        title: title, bytes: bytes, atMs: askedAtMs)
    }
  }
  let items: [Item]
  let complete: Bool
  let trouble: String?
}

struct HandoffOutcomeDTO: Decodable, Sendable {
  let handover: HandoffsDTO.Item?
  let stays: String?
}
