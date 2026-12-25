import CryptoKit
import Foundation
import Synchronization
import Testing

@testable import NessaFeatures

private enum ProductFixtureFailure: Error, Equatable { case notDispatched, uncertain }

/// Application port fixture. These tests verify repository scheduling; actual
/// native ticket, TLS and physical-release tests belong to the native package.
private actor ProductExchangeFixture: GatewayProductExchange {
  private var calls: [(String, Data)] = []
  private var registrations: [CheckedContinuation<Data, Error>] = []
  private var eventWaiter: CheckedContinuation<[Data], Error>?
  private var queued: [[Data]] = []
  private var stopped = false
  private var closes = 0
  private var creation: CheckedContinuation<Data, Error>?
  private let readyBytes: Data
  private let listResponse: Data?
  /// `channel.list` answers, one per call, in order.
  private var channelPages: [Data]
  private var releaseConfirmed: Bool
  private let closeFailure: (any Error)?
  private var readyCalls = 0
  /// Answers for any other method, one per call, in order.
  private var scripted: [String: [Data]]
  init(
    ready: Data = productReady(), listResponse: Data? = nil, channelPages: [Data] = [],
    scripted: [String: [Data]] = [:],
    releaseConfirmed: Bool = true, closeFailure: (any Error)? = nil
  ) {
    self.scripted = scripted
    readyBytes = ready
    self.listResponse = listResponse
    self.channelPages = channelPages
    self.releaseConfirmed = releaseConfirmed
    self.closeFailure = closeFailure
  }
  func ready() -> Data {
    readyCalls += 1
    return readyBytes
  }
  func request(method: String, parameters: Data) async throws -> Data {
    calls.append((method, parameters))
    if stopped { throw ProductFixtureFailure.notDispatched }
    if method == "conversation.followView" || method == "conversation.followList" {
      return try await withCheckedThrowingContinuation { registrations.append($0) }
    }
    if method == "conversation.list" {
      if let listResponse { return listResponse }
      return Data(
        #"{"type":"res","id":"9007199254740993","ok":true,"payload":{"conversations":[],"complete":true}}"#
          .utf8)
    }
    if method == "channel.list", !channelPages.isEmpty { return channelPages.removeFirst() }
    if var answers = scripted[method], !answers.isEmpty {
      let answer = answers.removeFirst()
      scripted[method] = answers
      return answer
    }
    if method == "conversation.create" {
      return try await withCheckedThrowingContinuation { creation = $0 }
    }
    return Data(#"{"type":"res","id":"18446744073709551614","ok":true,"payload":{}}"#.utf8)
  }
  func events() async throws -> [Data] {
    if stopped { throw ProductFixtureFailure.uncertain }
    if !queued.isEmpty { return queued.removeFirst() }
    return try await withCheckedThrowingContinuation { eventWaiter = $0 }
  }
  nonisolated func requestClose() { Task { await self.stop() } }
  func close() -> GatewayProductCloseObservation {
    stop()
    closes += 1
    return .init(released: releaseConfirmed, failure: closeFailure)
  }
  func stop() {
    stopped = true
    eventWaiter?.resume(throwing: ProductFixtureFailure.uncertain)
    eventWaiter = nil
    for waiter in registrations { waiter.resume(throwing: ProductFixtureFailure.uncertain) }
    registrations.removeAll()
  }
  func callCount(_ method: String) -> Int { calls.filter { $0.0 == method }.count }
  func parameters(_ method: String) -> Data? { calls.first { $0.0 == method }?.1 }
  func allParameters(_ method: String) -> [Data] { calls.filter { $0.0 == method }.map(\.1) }
  func pendingRegistrations() -> Int { registrations.count }
  func waitingForEvents() -> Bool { eventWaiter != nil }
  func closeCount() -> Int { closes }
  func readyCount() -> Int { readyCalls }
  func confirmRelease() { releaseConfirmed = true }
  func creationAccepted() -> Bool { creation != nil }
  func finishCreation(_ id: String) {
    creation?.resume(
      returning: Data(
        "{\"type\":\"res\",\"id\":\"18446744073709551614\",\"ok\":true,\"payload\":{\"conversationId\":\"\(id)\"}}"
          .utf8))
    creation = nil
  }
  func finishRegistration(_ result: Result<Data, Error>) {
    registrations.removeFirst().resume(with: result)
  }
  func emit(_ bytes: Data) {
    if let waiter = eventWaiter {
      eventWaiter = nil
      waiter.resume(returning: [bytes])
    } else {
      queued.append([bytes])
    }
  }
}

private func productReady(adding extra: [String] = []) -> Data {
  let methods = [
    "conversation.list", "conversation.followList", "conversation.followView", "follows.stop",
  ] + extra
  let listed = methods.map { "\"\($0)\"" }.joined(separator: ",")
  return Data(
    (#"{"version":1,"gatewayId":"gateway","principalId":"device","organizationId":"org","membershipId":"member","credentialId":"issued","audienceId":"phone","buildVersion":"0.0.0","complete":true,"expiresAt":null,"grants":[],"methods":["#
      + listed + "]}").utf8)
}
private let issueMethods = [
  "issue.follow", "issue.read", "issue.setStatus", "issue.handOff",
  "issue.update", "issue.comment", "issue.create",
]
private let taken = Data(#"{"type":"res","id":"18446744073709551614","ok":true,"payload":{}}"#.utf8)
/// What one follow is told: the fields beside its name.
private func changed(_ id: String, _ fields: String) -> Data {
  Data(
    #"{"type":"event","event":"follows.changed","payload":{"followId":"\#(id)",\#(fields)}}"#.utf8)
}
private extension ProductExchangeFixture {
  /// The names given to the follows asked with `method`, in order.
  func followIDs(_ method: String) -> [String] {
    allParameters(method).compactMap {
      (try? JSONSerialization.jsonObject(with: $0) as? [String: Any])?["followId"] as? String
    }
  }
}
private func eventually(_ predicate: @Sendable () async -> Bool) async throws {
  for _ in 0..<500 {
    if await predicate() { return }
    try await Task.sleep(for: .milliseconds(2))
  }
  throw NessaGatewayError.timeout
}
private func connect(_ client: NessaGatewayClient, _ exchange: ProductExchangeFixture) async throws
  -> GatewayConnectionLease
{
  try await client.connectProduct(
    exchange, uploads: "ws://127.0.0.1:19743/session",
    scope: .init(address: "native-original", credential: "public-device-key", instance: "phone"))
}

@Test func productReadyUsesActualDelegatedIdentityAndEventWaitDoesNotBlockRequest() async throws {
  let exchange = ProductExchangeFixture()
  let client = NessaGatewayClient()
  let lease = try await connect(client, exchange)
  #expect(
    try await client.authenticatedSession(for: lease).snapshot.identity.credentialID == "issued")
  try await eventually { await exchange.waitingForEvents() }
  #expect(try await client.list().complete)
  #expect(await exchange.callCount("conversation.list") == 1)
  let params = try #require(await exchange.parameters("conversation.list"))
  let object = try #require(JSONSerialization.jsonObject(with: params) as? [String: Any])
  #expect(object["id"] == nil && object["type"] == nil)
  await client.disconnect()
  try await eventually { await exchange.closeCount() > 0 }
  await #expect(throws: NessaGatewayError.self) {
    try await client.authenticatedSession(for: lease)
  }
}

@Test func productRejectionRetainsCanonicalDetailsAndUsesOnlyPublishedCode() async throws {
  let response = Data(
    #"{"type":"res","id":"18446744073709551614","ok":false,"error":{"code":"model_unavailable","message":"Timed out; please retry","details":null}}"#
      .utf8)
  let exchange = ProductExchangeFixture(listResponse: response)
  let client = NessaGatewayClient()
  _ = try await connect(client, exchange)
  do {
    _ = try await client.list()
    Issue.record("Expected model refusal")
  } catch let failure as GatewayProductRejection {
    #expect(failure.code == "model_unavailable")
    #expect(failure.diagnostic == "Timed out; please retry")
    #expect(failure.details == Data("null".utf8))
    if case .modelUnavailable = failure.behavior {} else { Issue.record("Lost refusal behavior") }
    #expect(!ConnectionRecovery.retryable(failure))
  }
  await client.disconnect()
}

@Test func whatAFollowIsToldBeforeItsAnswerIsNotLost() async throws {
  let exchange = ProductExchangeFixture()
  let client = NessaGatewayClient()
  _ = try await connect(client, exchange)
  let follow = Task { try await client.follow(nil) }
  try await eventually { await exchange.pendingRegistrations() == 1 }
  let id = try #require(await exchange.followIDs("conversation.followList").first)
  await exchange.emit(changed(id, #""whole":true"#))
  await exchange.finishRegistration(.success(taken))
  let stream = try await follow.value
  var iterator = stream.makeAsyncIterator()
  if case .list(let list) = try await iterator.next() {
    #expect(list == .init(conversations: [], complete: true))
  } else {
    Issue.record("Missing first list")
  }
  await client.disconnect()
}

@Test func aFollowThatFailsLeavesTheOthersOpen() async throws {
  let exchange = ProductExchangeFixture()
  let client = NessaGatewayClient()
  _ = try await connect(client, exchange)
  let inbox = Task { try await client.follow(nil) }
  try await eventually { await exchange.pendingRegistrations() == 1 }
  await exchange.finishRegistration(.success(taken))
  let stream = try await inbox.value
  let thread = Task { try await client.follow("thread") }
  try await eventually { await exchange.pendingRegistrations() == 1 }
  await exchange.finishRegistration(.failure(ProductFixtureFailure.notDispatched))
  await #expect(throws: ProductFixtureFailure.notDispatched) { try await thread.value }
  let id = try #require(await exchange.followIDs("conversation.followList").first)
  await exchange.emit(changed(id, #""whole":true"#))
  var iterator = stream.makeAsyncIterator()
  if case .list(let list) = try await iterator.next() {
    #expect(list == .init(conversations: [], complete: true))
  } else {
    Issue.record("Missing first list")
  }
  await client.disconnect()
}

@Test func anotherChatReplacesTheOneFollowedAndTellsTheGatewayToStopIt() async throws {
  let exchange = ProductExchangeFixture()
  let client = NessaGatewayClient()
  _ = try await connect(client, exchange)
  let first = Task { try await client.follow("one") }
  try await eventually { await exchange.pendingRegistrations() == 1 }
  let second = Task { try await client.follow("two") }
  try await eventually { await exchange.pendingRegistrations() == 2 }
  await exchange.finishRegistration(.success(taken))
  await exchange.finishRegistration(.success(taken))
  await #expect(throws: CancellationError.self) { try await first.value }
  _ = try await second.value
  let asked = await exchange.followIDs("conversation.followView")
  try await eventually { await exchange.followIDs("follows.stop").contains(asked[0]) }
  await client.disconnect()
}

@Test func aRefusalToldBeforeTheAnswerIsNotLost() async throws {
  let exchange = ProductExchangeFixture()
  let client = NessaGatewayClient()
  _ = try await connect(client, exchange)
  let follow = Task { try await client.follow("thread") }
  try await eventually { await exchange.pendingRegistrations() == 1 }
  let id = try #require(await exchange.followIDs("conversation.followView").first)
  try await eventually { await exchange.waitingForEvents() }
  await exchange.emit(
    Data(
      #"{"type":"event","event":"follows.ended","payload":{"followId":"\#(id)","again":false,"refusal":{"code":"conversation_not_found"}}}"#
        .utf8))
  try await eventually { await exchange.waitingForEvents() }
  await exchange.finishRegistration(.success(taken))
  do {
    _ = try await follow.value
    Issue.record("a refused follow was opened")
  } catch let ended as ConversationFeedEnded {
    #expect(ended.code == "conversation_not_found")
  }
  await client.disconnect()
}

@Test func aFollowThatIsNeverAnsweredClosesTheConnection() async throws {
  let exchange = ProductExchangeFixture()
  let client = NessaGatewayClient()
  _ = try await connect(client, exchange)
  let inbox = Task { try await client.follow(nil) }
  try await eventually { await exchange.pendingRegistrations() == 1 }
  await exchange.finishRegistration(.success(taken))
  let stream = try await inbox.value
  let thread = Task { try await client.follow("thread") }
  try await eventually { await exchange.pendingRegistrations() == 1 }
  await exchange.finishRegistration(.failure(NessaGatewayError.timeout))
  await #expect(throws: NessaGatewayError.self) { try await thread.value }
  try await eventually { await exchange.closeCount() > 0 }
  var iterator = stream.makeAsyncIterator()
  await #expect(throws: NessaGatewayError.self) { _ = try await iterator.next() }
}

@Test func tasksThatNeverComeWholeEndTheirFollowAlone() async throws {
  let exchange = ProductExchangeFixture(ready: productReady(adding: issueMethods))
  let client = NessaGatewayClient(firstTasksWithin: .milliseconds(50))
  _ = try await connect(client, exchange)
  await #expect(throws: NessaGatewayError.self) { _ = try await client.followTasks(in: nil) }
  let id = try #require(await exchange.followIDs("issue.follow").first)
  try await eventually { await exchange.followIDs("follows.stop") == [id] }
  #expect(await exchange.closeCount() == 0)
  await client.disconnect()
}

@Test func aFollowEndedForAWhileIsAskedForAgain() async throws {
  let exchange = ProductExchangeFixture()
  let client = NessaGatewayClient()
  _ = try await connect(client, exchange)
  let follow = Task { try await client.follow(nil) }
  try await eventually { await exchange.pendingRegistrations() == 1 }
  await exchange.finishRegistration(.success(taken))
  let stream = try await follow.value
  let id = try #require(await exchange.followIDs("conversation.followList").first)
  await exchange.emit(changed(id, #""whole":true,"place":"p1""#))
  await exchange.emit(
    Data(
      #"{"type":"event","event":"follows.ended","payload":{"followId":"\#(id)","again":true}}"#
        .utf8))
  try await eventually { await exchange.pendingRegistrations() == 1 }
  let asked = await exchange.allParameters("conversation.followList")[1]
  let again = try #require(JSONSerialization.jsonObject(with: asked) as? [String: Any])
  #expect(again["after"] as? String == "p1" && again["followId"] as? String != id)
  await exchange.finishRegistration(.success(taken))
  withExtendedLifetime(stream) {}
  await client.disconnect()
}

@Test func aLostConnectionEndsAFollowThatWaitsForItsAnswer() async throws {
  let exchange = ProductExchangeFixture()
  let client = NessaGatewayClient()
  let lease = try await connect(client, exchange)
  let follow = Task { try await client.follow(nil) }
  try await eventually { await exchange.pendingRegistrations() == 1 }
  await client.disconnect()
  await #expect(throws: (any Error).self) { try await follow.value }
  try await eventually { await exchange.closeCount() > 0 }
  await #expect(throws: NessaGatewayError.self) {
    try await client.authenticatedSession(for: lease)
  }
  let next = ProductExchangeFixture()
  let replacement = try await connect(client, next)
  #expect(replacement != lease)
  #expect(try await client.list().complete)
  await client.disconnect()
}

@Test func productFactualCommandAcknowledgmentSurvivesLeaseRetirement() async throws {
  let exchange = ProductExchangeFixture()
  let client = NessaGatewayClient()
  let lease = try await connect(client, exchange)
  let id = UUID().uuidString.lowercased()
  let command = PreparedConversationCommand.create(
    .init(
      requestID: UUID().uuidString.lowercased(), conversationID: id, agent: nil, model: nil))
  let request = Task {
    try await client.dispatch(
      command, connection: lease,
      scope: .init(address: "native-original", credential: "public-device-key", instance: "phone"))
  }
  try await eventually { await exchange.creationAccepted() }
  // Factual native completion can precede disconnect while off-UI capture lags.
  request.cancel()
  await client.disconnect()
  await exchange.finishCreation(id)
  #expect(try await request.value == .created(id))
  await #expect(throws: NessaGatewayError.self) {
    try await client.authenticatedSession(for: lease)
  }
}

@Test(arguments: [false, true])
func productReplacementUsesReleaseFactSeparatelyFromHistoricalFault(released: Bool) async throws {
  let old = ProductExchangeFixture(
    releaseConfirmed: released,
    closeFailure: ProductFixtureFailure.uncertain)
  let client = NessaGatewayClient()
  _ = try await connect(client, old)
  await client.disconnect()
  let replacement = ProductExchangeFixture()
  if released {
    _ = try await connect(client, replacement)
    #expect(await replacement.readyCount() == 1)
    #expect(try await client.list().complete)
  } else {
    await #expect(throws: ProductFixtureFailure.uncertain) {
      try await connect(client, replacement)
    }
    #expect(await replacement.readyCount() == 0)
    #expect(await replacement.closeCount() == 1)
  }
  await client.disconnect()
}

@Test func productPretransferChildKeepsItsOwnUnconfirmedReleaseBarrier() async throws {
  let old = ProductExchangeFixture(
    releaseConfirmed: false,
    closeFailure: ProductFixtureFailure.uncertain)
  let client = NessaGatewayClient()
  _ = try await connect(client, old)
  await client.disconnect()
  let untransferred = ProductExchangeFixture(releaseConfirmed: false)
  await #expect(throws: ProductFixtureFailure.uncertain) {
    try await connect(client, untransferred)
  }
  #expect(await untransferred.readyCount() == 0)
  await old.confirmRelease()
  let blocked = ProductExchangeFixture()
  await #expect(throws: NessaGatewayError.self) { try await connect(client, blocked) }
  #expect(await blocked.readyCount() == 0)
  // The earlier source's release cannot settle the other child's actual owner.
  await untransferred.confirmRelease()
  let replacement = ProductExchangeFixture()
  _ = try await connect(client, replacement)
  #expect(await replacement.readyCount() == 1)
  #expect(try await client.list().complete)
  await client.disconnect()
}

private func channelPage(
  _ channels: [String], complete: Bool, cursor: String?,
  homeBox: String? = nil, twinOf: String? = nil
) -> Data {
  let box = homeBox.map { "\"\($0)\"" } ?? "null"
  let twins = homeBox.map { "[{\"box\":\"\($0)\",\"channel\":\"ch_cccccccccc\"}]" } ?? "[]"
  let root = twinOf ?? "null"
  let list = channels.map {
    "{\"channelId\":\"\($0)\",\"name\":\"\($0)\",\"folder\":\"/tmp/\($0)\","
      + "\"agent\":null,\"model\":null,\"approvalMode\":\"ask\",\"notes\":\"\",\"createdAtMs\":1,"
      + "\"folderMade\":false,\"coordinatorConversationId\":null,\"coordinatorOn\":true,"
      + "\"owner\":{\"kind\":\"person\",\"id\":\"owner\"},"
      + "\"place\":{\"version\":0,\"homeBox\":\(box),\"twins\":\(twins)},\"twinOf\":\(root)}"
  }.joined(separator: ",")
  let next = cursor.map { ",\"cursor\":\"\($0)\"" } ?? ""
  return Data(
    "{\"type\":\"res\",\"id\":\"18446744073709551614\",\"ok\":true,\"payload\":{\"channels\":[\(list)],\"complete\":\(complete)\(next)}}"
      .utf8)
}

@Test func channelPagesFollowTheCursorToTheEnd() async throws {
  let exchange = ProductExchangeFixture(channelPages: [
    channelPage(["ch_aaaaaaaaaa"], complete: false, cursor: "ch_aaaaaaaaaa"),
    channelPage(["ch_bbbbbbbbbb"], complete: true, cursor: nil),
  ])
  let client = NessaGatewayClient()
  _ = try await connect(client, exchange)
  #expect(try await client.channels().map(\.channelId) == ["ch_aaaaaaaaaa", "ch_bbbbbbbbbb"])
  #expect(await exchange.callCount("channel.list") == 2)
  await client.disconnect()
}

// A channel may start its sessions on a Cloud Box and be a twin of a channel
// on another gateway. The wire contract is what refuses unknown shapes; the
// phone keeps no place.
@Test func aChannelOnACloudBoxOrTwinOfAnotherGatewayIsListed() async throws {
  let box = "0123abcd-0123-4abc-8def-0123456789ab"
  let root =
    "{\"gateway\":\"home\",\"channel\":\"default\",\"coordinator\":\"\(box)\"}"
  let exchange = ProductExchangeFixture(channelPages: [
    channelPage(["ch_aaaaaaaaaa"], complete: true, cursor: nil, homeBox: box, twinOf: root)
  ])
  let client = NessaGatewayClient()
  _ = try await connect(client, exchange)
  #expect(try await client.channels().map(\.channelId) == ["ch_aaaaaaaaaa"])
  await client.disconnect()
}

@Test func anUnfinishedChannelListWithNowhereToGoIsRefused() async throws {
  let exchange = ProductExchangeFixture(channelPages: [
    channelPage(["ch_aaaaaaaaaa"], complete: false, cursor: nil)
  ])
  let client = NessaGatewayClient()
  _ = try await connect(client, exchange)
  await #expect(throws: NessaGatewayError.invalidFrame) { try await client.channels() }
  await client.disconnect()
}

@Test func aChannelCursorSeenBeforeIsRefusedRatherThanFollowedForEver() async throws {
  let exchange = ProductExchangeFixture(channelPages: [
    channelPage([], complete: false, cursor: "ch_aaaaaaaaaa"),
    channelPage([], complete: false, cursor: "ch_bbbbbbbbbb"),
    channelPage([], complete: false, cursor: "ch_aaaaaaaaaa"),
  ])
  let client = NessaGatewayClient()
  _ = try await connect(client, exchange)
  await #expect(throws: NessaGatewayError.invalidFrame) { try await client.channels() }
  #expect(await exchange.callCount("channel.list") == 3)
  await client.disconnect()
}

private func reviewsWaiting(_ conversations: [String]) -> Data {
  let reviews = conversations.map {
    "{\"conversationId\":\"\($0)\",\"executionId\":\"run\",\"permissionId\":\"p\",\"tool\":\"shell\"}"
  }.joined(separator: ",")
  return Data(
    "{\"type\":\"event\",\"event\":\"permission.reviewWaiting\",\"payload\":{\"reviews\":[\(reviews)]}}"
      .utf8)
}

@Test func reviewAnnouncementsReachListenersAndTheLatestGreetsALateOne() async throws {
  let chat = "00000000-0000-4000-8000-000000000002"
  let exchange = ProductExchangeFixture()
  let client = NessaGatewayClient()
  _ = try await connect(client, exchange)
  var early = await client.waitingReviews().makeAsyncIterator()
  try await eventually { await exchange.waitingForEvents() }
  await exchange.emit(reviewsWaiting([chat]))
  #expect(await early.next()?.conversationIDs == [chat])
  // Someone listening only now still hears what waits.
  var late = await client.waitingReviews().makeAsyncIterator()
  #expect(await late.next()?.conversationIDs == [chat])
  try await eventually { await exchange.waitingForEvents() }
  await exchange.emit(reviewsWaiting([]))
  #expect(await early.next()?.reviews.isEmpty == true)
  // The connection ending ends every listener.
  await client.disconnect()
  #expect(await early.next() == nil)
}

@Test func aReviewAnnouncementOffTheGatewaysShapeEndsOnlyTheReviewFeed() async throws {
  let chat = "00000000-0000-4000-8000-000000000002"
  let exchange = ProductExchangeFixture()
  let client = NessaGatewayClient()
  _ = try await connect(client, exchange)
  var listener = await client.waitingReviews().makeAsyncIterator()
  try await eventually { await exchange.waitingForEvents() }
  await exchange.emit(reviewsWaiting(["not-a-conversation-id"]))
  #expect(await listener.next() == nil)
  // Later notices on this connection are not trusted either, and nobody new hears them.
  try await eventually { await exchange.waitingForEvents() }
  await exchange.emit(reviewsWaiting([chat]))
  try await eventually { await exchange.waitingForEvents() }
  var late = await client.waitingReviews().makeAsyncIterator()
  #expect(await late.next() == nil)
  // The connection itself stays up.
  #expect(await exchange.closeCount() == 0)
  _ = try await client.list()
  await client.disconnect()
}

private func answered(_ payload: String) -> Data {
  Data("{\"type\":\"res\",\"id\":\"18446744073709551614\",\"ok\":true,\"payload\":\(payload)}".utf8)
}
private func refusedWith(_ code: String) -> Data {
  Data(
    "{\"type\":\"res\",\"id\":\"18446744073709551614\",\"ok\":false,\"error\":{\"code\":\"\(code)\",\"message\":\"internal words\"}}"
      .utf8)
}
private let uploadTicket = String(repeating: "ab", count: 32)
private func ticketAnswer() -> Data {
  answered(
    "{\"requestId\":\"r\",\"state\":\"upload_required\",\"ticket\":\"\(uploadTicket)\",\"expiresAtMs\":\(Int(Date().timeIntervalSince1970 * 1000) + 60_000),\"digest\":null,\"mimeType\":null,\"size\":null}"
  )
}
private func connectLinked(_ client: NessaGatewayClient, _ exchange: ProductExchangeFixture)
  async throws
{
  _ = try await client.connectLinked(
    exchange,
    scope: .init(address: "native-original", credential: "public-device-key", instance: "phone"))
}
private struct WrittenPiece: Decodable {
  let ticket: String
  let offset: Int
  let data: String
  let last: Bool
}

@Test func overTheMacLinkAPhotoGoesUpInPiecesOverTheSession() async throws {
  let bytes = Data((0..<(70 * 1024)).map { UInt8($0 % 251) })
  let digest = "sha256:" + SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
  let exchange = ProductExchangeFixture(scripted: [
    "attachment.begin": [ticketAnswer()],
    "attachment.write": [
      answered(#"{"received":32768,"digest":null,"mimeType":null,"size":null}"#),
      answered(#"{"received":65536,"digest":null,"mimeType":null,"size":null}"#),
      answered(
        "{\"received\":\(bytes.count),\"digest\":\"\(digest)\",\"mimeType\":\"image/png\",\"size\":\(bytes.count)}"
      ),
    ],
  ])
  let client = NessaGatewayClient()
  try await connectLinked(client, exchange)
  let image = try await client.uploadPhoneAttachment(
    DraftAttachment(name: "photo.png", mimeType: "image/png", data: bytes),
    conversationID: "00000000-0000-4000-8000-000000000001")
  #expect(image == NessaStoredAttachment(digest: digest, mimeType: "image/png", size: bytes.count))
  let pieces = try await exchange.allParameters("attachment.write").map {
    try JSONDecoder().decode(WrittenPiece.self, from: $0)
  }
  #expect(pieces.map(\.offset) == [0, 32768, 65536])
  #expect(pieces.map(\.last) == [false, false, true])
  #expect(pieces.allSatisfy { $0.ticket == uploadTicket })
  #expect(Data(pieces.compactMap { Data(base64Encoded: $0.data) }.joined()) == bytes)
  await client.disconnect()
}

@Test(arguments: [
  (
    "unknown_method",
    "Update Nessa on your Mac to send attachments from your phone. Your draft has been kept."
  ),
  ("upload_failed", "The attachment didn’t finish sending. Your draft has been kept."),
  ("image_too_large", "This photo is too large to send. Try a smaller one."),
])
func aRefusedPieceIsToldInPlainWords(code: String, words: String) async throws {
  let exchange = ProductExchangeFixture(scripted: [
    "attachment.begin": [ticketAnswer()], "attachment.write": [refusedWith(code)],
  ])
  let client = NessaGatewayClient()
  try await connectLinked(client, exchange)
  do {
    _ = try await client.uploadPhoneAttachment(
      DraftAttachment(name: "photo.png", mimeType: "image/png", data: Data([1, 2, 3])),
      conversationID: "00000000-0000-4000-8000-000000000001")
    Issue.record("the upload should have been refused")
  } catch {
    #expect(error.localizedDescription == words)
  }
  #expect(await exchange.callCount("attachment.write") == 1)
  await client.disconnect()
}

@Test(arguments: ["application/pdf", "application/zip", "text/plain"])
func aFileCrossesTheNativeLinkAndBothSendLookupsKeepItsOriginalReference(media: String) async throws
{
  let bytes = Data((0..<(70 * 1024)).map { UInt8($0 % 251) })
  let digest = "sha256:" + SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
  let identity = MessageCommandIdentity()
  let scope = PhoneCacheScope(
    address: "native-original", credential: "public-device-key", instance: "phone")
  let exchange = ProductExchangeFixture(scripted: [
    "attachment.begin": [ticketAnswer()],
    "attachment.write": [
      answered(#"{"received":32768}"#), answered(#"{"received":65536}"#),
      answered(
        "{\"received\":\(bytes.count),\"digest\":\"\(digest)\",\"mimeType\":\"\(media)\",\"size\":\(bytes.count)}"
      ),
    ],
    "conversation.receipt": [answered("{\"found\":false,\"requestId\":\"\(identity.requestID)\"}")],
  ])
  let client = NessaGatewayClient()
  let lease = try await client.connectLinked(exchange, scope: scope)
  let file = DraftAttachment(name: "phone-file.txt", mimeType: media, data: bytes)
  _ = try await client.send(
    "", attachments: [file], conversationID: "00000000-0000-4000-8000-000000000001",
    identity: identity, replyTo: nil)
  let original = NessaUploadedFile(
    digest: digest, mimeType: media, size: bytes.count, name: file.name)
  let command = PreparedConversationCommand.submit(
    .init(
      requestID: identity.requestID, conversationID: "00000000-0000-4000-8000-000000000001",
      executionID: identity.executionID, text: "", uploads: [original]))
  _ = try await client.receipt(command, connection: lease, scope: scope)
  for method in ["conversation.send", "conversation.receipt"] {
    let parameters = try #require(await exchange.allParameters(method).last)
    let object = try #require(JSONSerialization.jsonObject(with: parameters) as? [String: Any])
    let uploads = try #require(object["uploads"] as? [[String: Any]])
    #expect(uploads.count == 1)
    #expect(uploads[0]["digest"] as? String == digest)
    #expect(uploads[0]["mimeType"] as? String == media)
    #expect(uploads[0]["name"] as? String == file.name)
    #expect(uploads[0]["size"] as? Int == bytes.count)
    #expect((object["attachments"] as? [Any])?.isEmpty == true)
    #expect((object["files"] as? [Any])?.isEmpty == true)
  }
  let pieces = try await exchange.allParameters("attachment.write").map {
    try JSONDecoder().decode(WrittenPiece.self, from: $0)
  }
  #expect(Data(pieces.compactMap { Data(base64Encoded: $0.data) }.joined()) == bytes)
  await client.disconnect()
}

@Test func aProductBindingCannotUploadSendLookupOrStopOnAReplacementScope() async throws {
  let client = NessaGatewayClient()
  let a = PhoneCacheScope(address: "a", credential: "a", instance: "a")
  let b = PhoneCacheScope(address: "b", credential: "b", instance: "b")
  let first = ProductExchangeFixture()
  _ = try await client.connectProduct(first, uploads: nil, scope: a)
  let original = client.transport(for: a)
  let replacement = ProductExchangeFixture()
  _ = try await client.connectProduct(replacement, uploads: nil, scope: b)
  let intent = try PhoneSendIntent(
    conversationID: "00000000-0000-4000-8000-000000000001",
    commandID: "00000000-0000-4000-8000-000000000002",
    turnID: "00000000-0000-4000-8000-000000000003", text: "", images: [],
    uploads: [
      .init(
        digest: "sha256:" + String(repeating: "a", count: 64), mimeType: "text/plain", size: 1,
        name: "notes.txt")
    ])
  await #expect(throws: NessaGatewayError.self) {
    _ = try await original.uploadPhoneAttachment(
      .init(name: "notes.txt", mimeType: "text/plain", data: Data([1])),
      conversationID: intent.conversationID)
  }
  #expect(
    await original.phoneStop(
      conversationID: intent.conversationID, requestID: intent.commandID, executionID: intent.turnID
    ) == .lost)
  #expect(
    await original.phoneLookupStop(
      conversationID: intent.conversationID, requestID: intent.commandID, executionID: intent.turnID
    ) == .lost)
  #expect(await original.send(intent) == .lost)
  #expect(await original.lookup(intent) == .lost)
  #expect(await replacement.callCount("attachment.begin") == 0)
  #expect(await replacement.callCount("attachment.write") == 0)
  #expect(await replacement.callCount("conversation.stop") == 0)
  #expect(await replacement.callCount("conversation.send") == 0)
  #expect(await replacement.callCount("conversation.receipt") == 0)
  await client.disconnect()
}

private let waitingChat = "00000000-0000-4000-8000-000000000003"
private let waitingKey = String(repeating: "c", count: 32)
/// A view as the gateway sends it while a review waits: the review by its key alone.
private func waitingView() -> Data {
  answered(
    "{\"conversationId\":\"\(waitingChat)\",\"revision\":\"r:1\",\"serverNowMs\":1,\"messages\":[],\"pending\":[],\"permissions\":[{\"review\":\"\(waitingKey)\",\"origin\":\"harness\",\"toolName\":\"Bash\"}],\"tools\":[],\"truncated\":false,\"queueComplete\":true,\"transcriptState\":\"complete\",\"title\":null,\"questions\":[],\"artifacts\":[],\"notes\":[],\"handoffs\":[],\"unreadable\":[],\"unreadableTruncated\":false,\"approvalModes\":[],\"model\":\"m\"}"
  )
}
/// What `conversation.permissionReview` hands out for that review, in two ranges.
private func reviewPieces() throws -> (answers: [Data], split: Int) {
  let review = try JSONSerialization.data(withJSONObject: [
    "review": waitingKey, "executionId": "run-1", "permissionId": "p-1", "toolId": "Bash",
    "title": "Run ls", "toolName": "Bash", "argumentsJson": "{\"command\":\"ls\"}",
    "origin": ["kind": "harness"], "ask": "tool",
    "options": [
      ["id": "allow_once", "label": "Allow once", "effect": "allow"],
      ["id": "reject", "label": "Deny", "effect": "deny"],
    ],
  ])
  let half = review.count / 2
  let answers = [review.prefix(half), review.suffix(from: half)].enumerated().map {
    index, bytes in
    answered(
      "{\"offset\":\(index == 0 ? 0 : half),\"totalBytes\":\(review.count),\"data\":\"\(Data(bytes).base64EncodedString())\"}"
    )
  }
  return (answers, half)
}

@Test func aChatWaitingOnAReviewReadsAndShowsWhatTheReviewAsks() async throws {
  // A view lists a waiting review by its key alone: before, the phone read that entry as a
  // full review, failed with "The data couldn't be read because it is missing", and showed
  // no card, so the review was denied for want of an answer.
  let pieces = try reviewPieces()
  let exchange = ProductExchangeFixture(scripted: [
    "conversation.read": [waitingView(), waitingView()],
    "conversation.permissionReview": pieces.answers,
  ])
  let client = NessaGatewayClient()
  try await connectLinked(client, exchange)
  let service = MessagingService(repository: client)
  let view = try await service.read(waitingChat)
  #expect(view.reviews.map(\.review) == [waitingKey])
  let permission = try #require(view.permissions.first)
  #expect(permission.review == waitingKey)
  #expect(permission.title == "Run ls")
  #expect(permission.argumentsJson == "{\"command\":\"ls\"}")
  #expect(permission.options.map(\.id) == ["allow_once", "reject"])
  let ranges = try await exchange.allParameters("conversation.permissionReview").map {
    try JSONSerialization.jsonObject(with: $0) as? [String: Any]
  }
  #expect(ranges.map { $0?["offset"] as? Int } == [0, pieces.split])
  #expect(ranges.allSatisfy { $0?["review"] as? String == waitingKey })
  // The chat's next view reuses the review already read.
  #expect(try await service.read(waitingChat).permissions == [permission])
  #expect(await exchange.callCount("conversation.permissionReview") == 2)
  // The answer names the review it answers, which the gateway requires.
  try await service.answer(permission, option: permission.options[0], conversationID: waitingChat)
  let answer = try #require(
    try await exchange.parameters("conversation.answer").flatMap {
      try JSONSerialization.jsonObject(with: $0) as? [String: Any]
    })
  #expect(answer["review"] as? String == waitingKey)
  #expect(answer["executionId"] as? String == "run-1")
  #expect(answer["permissionId"] as? String == "p-1")
  #expect(answer["optionId"] as? String == "allow_once")
  await client.disconnect()
}

@Test func aReviewThatCanNoLongerBeReadLeavesTheChatReadable() async throws {
  // Answered on the Mac between the two reads: the chat still shows, without the card.
  let exchange = ProductExchangeFixture(scripted: [
    "conversation.read": [waitingView()],
    "conversation.permissionReview": [refusedWith("stale_permission")],
  ])
  let client = NessaGatewayClient()
  try await connectLinked(client, exchange)
  let view = try await MessagingService(repository: client).read(waitingChat)
  #expect(view.reviews.count == 1)
  #expect(view.permissions.isEmpty)
  await client.disconnect()
}

private func issueCard(_ number: Int, status: String, seq: Int) -> String {
  "{\"issueId\":\"iss_\(String(repeating: "0", count: 30))\(String(format: "%02d", number))\",\"number\":\(number),\"projectId\":\"default\",\"title\":\"Task \(number)\",\"descriptionBytes\":0,\"status\":\"\(status)\",\"priority\":\"none\",\"labels\":[],\"external\":[],\"createdBy\":{\"kind\":\"person\",\"id\":\"p\"},\"createdAt\":1,\"updatedAt\":2,\"version\":1,\"changeSeq\":\(seq),\"helpers\":[],\"childCount\":0,\"doneChildren\":0,\"helperCount\":0,\"entryCount\":0,\"lastEntryAt\":0}"
}

/// Follows the tasks and tells them whole, each card as one part.
private func followTasks(
  _ client: NessaGatewayClient, _ exchange: ProductExchangeFixture, telling cards: [String]
) async throws -> (NessaTaskFeed, String) {
  let follow = Task { try await client.followTasks(in: nil) }
  try await eventually { await exchange.callCount("issue.follow") == 1 }
  let id = try #require(await exchange.followIDs("issue.follow").first)
  for (index, card) in cards.enumerated() {
    let start = index == 0 ? #""whole":true,"# : ""
    let more = index < cards.count - 1 ? #""more":true,"# : ""
    await exchange.emit(changed(id, #"\#(start)\#(more)"change":{"issue":\#(card)}"#))
  }
  return (try await follow.value, id)
}

@Test func tasksAreFollowedWholeAndThenAsTheyChange() async throws {
  let exchange = ProductExchangeFixture(ready: productReady(adding: issueMethods), scripted: [
    "issue.setStatus": [
      Data(
        #"{"type":"res","id":"18446744073709551614","ok":false,"error":{"code":"issue_stale","message":"stale"}}"#
          .utf8)
    ]
  ])
  let client = NessaGatewayClient()
  _ = try await connect(client, exchange)
  #expect(await client.taskAbilities() == .all)
  let (feed, id) = try await followTasks(
    client, exchange,
    telling: [issueCard(1, status: "todo", seq: 1), issueCard(2, status: "done", seq: 1)])
  #expect(feed.snapshot.map(\.number) == [1, 2])
  let params = try #require(await exchange.parameters("issue.follow"))
  let asked = try #require(JSONSerialization.jsonObject(with: params) as? [String: Any])
  #expect(asked["closedSince"] != nil && asked["after"] == nil && asked["projectId"] == nil)
  await exchange.emit(
    changed(id, #""change":{"issue":\#(issueCard(1, status: "working", seq: 3))}"#))
  var changes = feed.changes.makeAsyncIterator()
  guard case .changed(let moved) = try await changes.next() else {
    Issue.record("expected a change")
    return
  }
  #expect(moved.map(\.status) == [.working])
  await #expect(throws: NessaTaskRefusal(code: "issue_stale")) {
    _ = try await client.moveTask(feed.snapshot[0], by: .setStatus(.close))
  }
  let release = try #require(await exchange.parameters("issue.setStatus"))
  let sent = try #require(JSONSerialization.jsonObject(with: release) as? [String: Any])
  #expect(sent["action"] as? String == "close" && sent["version"] as? Int == 1)
  await client.disconnect()
  await #expect(throws: (any Error).self) { _ = try await changes.next() }
}

@Test func tasksAreNotAskedOfAMacThatDoesNotAdvertiseThem() async throws {
  let exchange = ProductExchangeFixture()
  let client = NessaGatewayClient()
  _ = try await connect(client, exchange)
  #expect(await client.taskAbilities().isEmpty)
  do {
    _ = try await client.followTasks(in: nil)
    Issue.record("followed tasks the Mac does not advertise")
  } catch let refusal as NessaTaskRefusal {
    #expect(refusal.reason == .unsupported)
  }
  #expect(await exchange.allParameters("issue.follow").isEmpty)
  await client.disconnect()
  #expect(await client.taskAbilities().isEmpty)
}

@Test func aForbiddenTaskReadIsAnOlderMacNotARefusedChange() async throws {
  let exchange = ProductExchangeFixture(
    ready: productReady(adding: ["issue.follow"]),
    scripted: [
      "issue.follow": [
        Data(
          #"{"type":"res","id":"18446744073709551614","ok":false,"error":{"code":"forbidden","message":"denied"}}"#
            .utf8)
      ]
    ])
  let client = NessaGatewayClient()
  _ = try await connect(client, exchange)
  #expect(await client.taskAbilities() == .follow)
  do {
    _ = try await client.followTasks(in: nil)
    Issue.record("a forbidden follow succeeded")
  } catch let refusal as NessaTaskRefusal {
    #expect(refusal.reason == .unsupported)
    #expect(TaskCopy.message(refusal) == "Tasks need a newer Nessa on your Mac.")
  }
  await client.disconnect()
}

@Test func oneUnreadableCardLeavesTheRest() async throws {
  let unknown = issueCard(2, status: "todo", seq: 1).replacingOccurrences(
    of: #""status":"todo""#, with: #""status":"someday""#)
  let exchange = ProductExchangeFixture(ready: productReady(adding: issueMethods))
  let client = NessaGatewayClient()
  _ = try await connect(client, exchange)
  let (feed, id) = try await followTasks(
    client, exchange,
    telling: [issueCard(1, status: "todo", seq: 1), unknown, #"{"issueId":7}"#])
  #expect(feed.snapshot.map(\.number) == [1])
  await exchange.emit(changed(id, #""more":true,"change":{"issue":\#(unknown)}"#))
  await exchange.emit(
    changed(id, #""change":{"issue":\#(issueCard(1, status: "done", seq: 3))}"#))
  var changes = feed.changes.makeAsyncIterator()
  guard case .changed(let tasks) = try await changes.next() else {
    Issue.record("expected a change")
    return
  }
  #expect(tasks.map(\.status) == [.done])
  await client.disconnect()
}

private let heldChat = "00000000-0000-4000-8000-000000000004"
private func heldFile(_ bytes: Data, digest: String? = nil) -> NessaUploadedFile {
  let sha = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
  return .init(
    digest: digest ?? "sha256:" + sha, mimeType: "application/pdf", size: bytes.count,
    name: "plan.pdf")
}
private func heldRange(_ bytes: Data, at offset: Int) -> Data {
  answered("{\"offset\":\(offset),\"data\":\"\(bytes.base64EncodedString())\"}")
}
/// The ranges a sink was handed, in order.
private final class HeldChunks: Sendable {
  private let chunks = Mutex<[Data]>([])
  func add(_ data: Data) { chunks.withLock { $0.append(data) } }
  var values: [Data] { chunks.withLock { $0 } }
}

@Test func aHeldFileIsReadRangeByRangeRetryingABusyGatewayAndChecked() async throws {
  let split = NessaGatewayClient.heldFilePieceBytes
  let bytes = Data((0..<(split + 10)).map { UInt8($0 % 251) })
  let exchange = ProductExchangeFixture(scripted: [
    "artifact.read": [
      heldRange(bytes.prefix(split), at: 0), refusedWith("temporarily_unavailable"),
      heldRange(bytes.suffix(from: split), at: split),
    ]
  ])
  let client = NessaGatewayClient()
  try await connectLinked(client, exchange)
  let file = heldFile(bytes)
  let chunks = HeldChunks()
  // Through the service, as an upload's attachment names it.
  try await MessagingService(repository: client).readFile(
    NessaFileAttachment(held: file), conversationID: heldChat, into: chunks.add)
  // Each range is handed on as it arrives, never the whole file at once.
  #expect(chunks.values.map(\.count) == [split, 10])
  #expect(chunks.values.reduce(Data(), +) == bytes)
  let ranges = try await exchange.allParameters("artifact.read").map {
    try #require(try JSONSerialization.jsonObject(with: $0) as? [String: Any])
  }
  #expect(ranges.map { $0["offset"] as? Int } == [0, split, split])
  #expect(ranges.allSatisfy { $0["maxBytes"] as? Int == split })
  #expect(ranges.allSatisfy { $0["digest"] as? String == file.digest })
  #expect(ranges.allSatisfy { $0["mimeType"] as? String == "application/pdf" })
  #expect(ranges.allSatisfy { $0["size"] as? Int == bytes.count })
  #expect(ranges.allSatisfy { $0["conversationId"] as? String == heldChat })
  await client.disconnect()
}

@Test func aHeldFileThatIsGoneOrNotTheOneNamedIsNeverHandedOut() async throws {
  let bytes = Data("contents".utf8)
  let exchange = ProductExchangeFixture(scripted: [
    "artifact.read": [refusedWith("attachment_not_found"), heldRange(bytes, at: 0)]
  ])
  let client = NessaGatewayClient()
  try await connectLinked(client, exchange)
  await #expect(throws: HeldFileError.notHeld) {
    try await client.readHeldFile(heldFile(bytes), conversationID: heldChat) { _ in }
  }
  // The bytes were handed on, but the whole is checked at the end and refused.
  let wrong = heldFile(bytes, digest: "sha256:" + String(repeating: "0", count: 64))
  let chunks = HeldChunks()
  await #expect(throws: HeldFileError.integrity) {
    try await client.readHeldFile(wrong, conversationID: heldChat, into: chunks.add)
  }
  #expect(chunks.values == [bytes])
  await client.disconnect()
}

@Test func aGatewayBusyThroughEveryRetryFailsTheRead() async throws {
  let bytes = Data("contents".utf8)
  let busy = refusedWith("temporarily_unavailable")
  let exchange = ProductExchangeFixture(scripted: ["artifact.read": [busy, busy, busy, busy]])
  let client = NessaGatewayClient()
  try await connectLinked(client, exchange)
  await #expect(throws: (any Error).self) {
    try await client.readHeldFile(heldFile(bytes), conversationID: heldChat) { _ in }
  }
  #expect(
    await exchange.callCount("artifact.read") == NessaGatewayClient.heldFileBusyDelays.count + 1)
  await client.disconnect()
}

@Test func aRangeAtTheWrongOffsetOrLargerThanAskedIsRefused() async throws {
  let split = NessaGatewayClient.heldFilePieceBytes
  let bytes = Data(repeating: 1, count: split + 1)
  let exchange = ProductExchangeFixture(scripted: [
    "artifact.read": [heldRange(bytes.prefix(4), at: 4), heldRange(bytes, at: 0)]
  ])
  let client = NessaGatewayClient()
  try await connectLinked(client, exchange)
  let chunks = HeldChunks()
  await #expect(throws: NessaGatewayError.invalidFrame) {
    try await client.readHeldFile(heldFile(bytes), conversationID: heldChat, into: chunks.add)
  }
  await #expect(throws: NessaGatewayError.invalidFrame) {
    try await client.readHeldFile(heldFile(bytes), conversationID: heldChat, into: chunks.add)
  }
  #expect(chunks.values.isEmpty)
  await client.disconnect()
}

@Test func aCancelledHeldFileReadAsksForNoMoreRanges() async throws {
  let split = NessaGatewayClient.heldFilePieceBytes
  let bytes = Data(repeating: 2, count: split * 2)
  let exchange = ProductExchangeFixture(scripted: [
    "artifact.read": [heldRange(bytes.prefix(split), at: 0), heldRange(bytes.suffix(split), at: split)]
  ])
  let client = NessaGatewayClient()
  try await connectLinked(client, exchange)
  let task = Task {
    try await client.readHeldFile(heldFile(bytes), conversationID: heldChat) { _ in
      // The reader goes away as the first range lands.
      withUnsafeCurrentTask { $0?.cancel() }
    }
  }
  await #expect(throws: CancellationError.self) { try await task.value }
  #expect(await exchange.callCount("artifact.read") == 1)
  await client.disconnect()
}

@Test func aConnectionThatAlsoFailedToCleanUpReadsAsWhatWentWrongFirst() {
  let failure = GatewayProductConnectionFailure(
    underlying: NessaGatewayError.disconnected, cleanup: NessaGatewayError.timeout)
  #expect(failure.localizedDescription == NessaGatewayError.disconnected.localizedDescription)
}
