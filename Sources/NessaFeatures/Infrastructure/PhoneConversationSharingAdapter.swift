import Foundation

extension NessaGatewayClient: GatewayConversationSharingProviding {
  public func ownerConversationChoices(on lease: GatewayConnectionLease) async throws
    -> PhoneConversationShareReceipt<NessaConversationList>
  {
    let (source, value): (AuthenticatedGatewaySession, SharingListDTO) = try await pairing(
      "sessions.list", params: SharingEmpty(), schema: "SessionsListParams", on: lease)
    return .init(source: source, value: value.value)
  }
  public func conversationShares(_ id: String, on lease: GatewayConnectionLease) async throws
    -> PhoneConversationShareReceipt<[PhoneConversationShare]>
  {
    // A conversation's grants can take several pages; every page of one read
    // names the same revision, and a moved revision is a changed list.
    var shares: [PhoneConversationShare] = []
    var cursor: SharingCursor?
    var first: (AuthenticatedGatewaySession, UInt64)?
    repeat {
      let (source, page): (AuthenticatedGatewaySession, SharingGrantsDTO) = try await pairing(
        "grants.list",
        params: SharingConversation(sessionId: id, limit: SharingConversation.page, after: cursor),
        schema: "GrantsListParams", on: lease)
      if let first, first.1 != page.changeRevision || first.0 != source {
        throw PhoneConversationSharingRefusal.changed
      }
      first = first ?? (source, page.changeRevision)
      shares += page.items
      cursor = page.next
      guard shares.count <= SharingConversation.most else { throw NessaGatewayError.invalidFrame }
    } while cursor != nil
    return .init(source: first!.0, value: shares)
  }
  public func setConversationRead(
    _ intent: PhoneConversationShareIntent, on lease: GatewayConnectionLease
  )
    async throws -> PhoneConversationShareReceipt<PhoneConversationShareAcknowledgment>
  {
    let source = try authenticatedSession(for: lease)
    guard source.snapshot.identity == intent.owner, let credential = intent.device.credentialID
    else { throw PhoneConversationSharingRefusal.changed }
    let (captured, value): (AuthenticatedGatewaySession, SharingMutationDTO) = try await pairing(
      "grants.set",
      params: SharingRead(
        sessionId: intent.conversationID,
        requestId: intent.requestID.uuidString.lowercased(), credentialId: credential),
      schema: "GrantsSetParams", on: lease)
    return .init(source: captured, value: value.value)
  }
}
struct SharingRead: Encodable {
  let sessionId: String
  let requestId: String
  let credentialId: String
  let capabilities = ["read"]
}
private struct SharingEmpty: Encodable {}
private struct SharingConversation: Encodable {
  static let page = 8
  /// The most grants one conversation holds.
  static let most = 64
  let sessionId: String
  let limit: Int
  let after: SharingCursor?
}
private struct SharingCursor: Codable, Equatable {
  let credentialId: String
  let grantedAtMs: UInt64
}
private struct SharingListDTO: Decodable {
  let value: NessaConversationList
  init(from decoder: Decoder) throws {
    try validateGatewayWire(decoder, named: "SessionsListResult")
    value = try NessaConversationList(from: decoder)
  }
}
private struct SharingGrantsDTO: Decodable {
  let items: [PhoneConversationShare]
  let changeRevision: UInt64
  let next: SharingCursor?
  private enum CodingKeys: String, CodingKey { case items, changeRevision, next }
  init(from decoder: Decoder) throws {
    try validateGatewayWire(decoder, named: "GrantsListResult")
    let values = try decoder.container(keyedBy: CodingKeys.self)
    items = try values.decode([PhoneConversationShare].self, forKey: .items)
    changeRevision = try values.decode(UInt64.self, forKey: .changeRevision)
    next = try values.decodeIfPresent(SharingCursor.self, forKey: .next)
  }
}
private struct SharingMutationDTO: Decodable {
  let value: PhoneConversationShareAcknowledgment
  init(from decoder: Decoder) throws {
    try validateGatewayWire(decoder, named: "GrantsSetResult")
    value = try PhoneConversationShareAcknowledgment(from: decoder)
  }
}
