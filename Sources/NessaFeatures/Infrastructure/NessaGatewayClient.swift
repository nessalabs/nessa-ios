import CryptoKit
import Foundation

/// Native implementation of Nessa's product v1 req/res protocol. Commands are never replayed.
public actor NessaGatewayClient: MessagingRepository, AgentDirectory, ChannelDirectory,
  ReviewNoticeSource, PermissionReviewReading, ConversationFollowing,
  ConnectionLeasing, PreparedCommandTransport, CommandRecoveryProviding,
  AuthenticatedGatewaySessionProviding, GatewayPairingManaging, EarlierTurnsReading,
  HeldFileReading
{
  public nonisolated var attachmentPolicy: AttachmentPolicy { .nessa }
  private var imageCache: AttachmentImageCache?
  public func imageData(for attachment: NessaStoredAttachment) async throws -> Data? {
    return await imageCache?.read(attachment.digest)
  }
  private var uploadURL: URL?
  private var socket: URLSessionWebSocketTask?
  private var product: (any GatewayProductExchange)?
  private struct ProductDrain {
    let exchange: any GatewayProductExchange
    let task: Task<GatewayProductCloseObservation, Never>
  }
  // Actual child identity, never a native wire request ID or correlation map.
  private var productDrains: [ObjectIdentifier: ProductDrain] = [:]
  private var reader: Task<Void, Never>?
  private struct PendingRequest {
    let continuation: CheckedContinuation<Data, Error>
    let strictEnvelope: Bool
    let failure: @Sendable (String?, String?, Data?) -> any Error
  }
  private var pending: [String: PendingRequest] = [:]
  private var timeouts: [String: Task<Void, Never>] = [:]
  private var eventListeners = GatewayEvents()
  /// The last waiting-reviews announcement on this connection, and who is listening for the
  /// next. Both end with the connection.
  private var latestReviews: WaitingReviews?
  private var reviewListeners: [UUID: AsyncStream<WaitingReviews>.Continuation] = [:]
  /// Set once this connection sent a review notice this build cannot read; its feed stays
  /// ended until the next connection.
  private var reviewsUnreadable = false
  /// Everything this connection follows; it ends with it.
  private var follows = GatewayFollows()
  /// The ids of the actions not known to be done; they outlive the connection.
  private var requestIDs = UnfinishedRequestIDs()
  private var challenge: Data?
  private var challengeWaiter: CheckedContinuation<Data, Error>?
  private var authenticated = false
  private var connectionGeneration = 0
  private var connectionLease: GatewayConnectionLease?
  private var connectionScope: PhoneCacheScope?
  private var authenticatedPublication: AuthenticatedGatewaySession?

  private let pairingAccepted: (@Sendable () async -> Void)?
  private let commands: JournaledGatewayCommands?
  private var commandBinding: JournaledGatewayCommands.Binding?
  private var commandBindingError: (any Error)?
  let firstTasksWithin: Duration
  public init(journal: PhoneCommandJournal? = nil) {
    commands = journal.map { JournaledGatewayCommands(journal: $0) }
    pairingAccepted = nil
    firstTasksWithin = .seconds(30)
  }
  init(firstTasksWithin: Duration) {
    commands = nil
    pairingAccepted = nil
    self.firstTasksWithin = firstTasksWithin
  }
  /// Internal ordering seam: the production initializer never installs this observer.
  init(pairingAccepted: @escaping @Sendable () async -> Void) {
    commands = nil
    self.pairingAccepted = pairingAccepted
    firstTasksWithin = .seconds(30)
  }
  public func connect(address: String, credential: String, instance: String) async throws {
    _ = try await connectWithLease(address: address, credential: credential, instance: instance)
  }
  public func connectWithLease(address: String, credential: String, instance: String) async throws
    -> GatewayConnectionLease
  {
    disconnect()
    let generation = connectionGeneration
    try await awaitProductDrain()
    guard generation == connectionGeneration else { throw NessaGatewayError.disconnected }
    let lease = GatewayConnectionLease()
    connectionLease = lease
    do {
      try await openConnection(
        address: address, credential: credential, instance: instance, generation: generation)
      guard generation == connectionGeneration else { throw NessaGatewayError.disconnected }
      if let commands, let scope = connectionScope {
        do {
          let binding = try await commands.bind(scope: scope, connection: lease)
          guard generation == connectionGeneration else { throw NessaGatewayError.disconnected }
          commandBinding = binding
        } catch {
          guard generation == connectionGeneration else { throw NessaGatewayError.disconnected }
          commandBindingError = error
        }
      }
      return lease
    } catch {
      if generation == connectionGeneration { close(error) }
      throw error
    }
  }
  /// Composition passes the child of the same retained native parent. Historical
  /// adoption and bootstrap authentication cannot manufacture this publication.
  /// `uploads` is the gateway address attachments are sent to; with none,
  /// attachments are not offered on this connection.
  func connectProduct(
    _ exchange: any GatewayProductExchange, uploads address: String?, scope: PhoneCacheScope
  ) async throws -> GatewayConnectionLease {
    disconnect()
    let generation = connectionGeneration
    do {
      try await awaitProductDrain()
      guard generation == connectionGeneration else { throw NessaGatewayError.disconnected }
      product = exchange
      let lease = GatewayConnectionLease()
      connectionLease = lease
      let ready = try JSONDecoder().decode(GatewayReadyDTO.self, from: await exchange.ready())
      guard generation == connectionGeneration else { throw NessaGatewayError.disconnected }
      authenticatedPublication = .init(connection: lease, snapshot: ready.snapshot)
      authenticated = true
      connectionScope = scope
      imageCache = AttachmentImageCache(scope: scope.key)
      if let address { try configureUploadEndpoint(address) } else { uploadURL = nil }
      if let commands {
        do {
          let binding = try await commands.bind(scope: scope, connection: lease)
          guard generation == connectionGeneration else { throw NessaGatewayError.disconnected }
          commandBinding = binding
        } catch {
          guard generation == connectionGeneration else { throw NessaGatewayError.disconnected }
          commandBindingError = error
        }
      }
      reader = Task { [weak self, exchange] in
        do {
          while !Task.isCancelled {
            let batch = try await exchange.events()
            await self?.receiveProduct(batch, generation: generation)
          }
        } catch { await self?.productFailed(error, generation: generation) }
      }
      return lease
    } catch {
      if generation == connectionGeneration { close(error) }
      // If admission never transferred this child, its physical owner still drains.
      let cleanup = await beginProductDrain(exchange).value
      if let failure = cleanup.failure {
        throw GatewayProductConnectionFailure(underlying: error, cleanup: failure)
      }
      throw error
    }
  }
  public func retire(_ lease: GatewayConnectionLease) {
    if connectionLease == lease { close(NessaGatewayError.disconnected) }
  }
  public func authenticatedSession(for lease: GatewayConnectionLease) throws
    -> AuthenticatedGatewaySession
  {
    try requireConnection()
    guard connectionLease == lease, let publication = authenticatedPublication,
      publication.connection == lease
    else { throw NessaGatewayError.disconnected }
    return publication
  }
  public func createDevice(on lease: GatewayConnectionLease) async throws
    -> GatewayPairingReceipt<GatewayPairingCreated>
  {
    let (source, value): (AuthenticatedGatewaySession, GatewayPairingCreatedDTO) =
      try await pairing(
        "pairings.create", params: PairingCreate(enrollee: .device), schema: "PairingsCreateParams",
        on: lease)
    return .init(source: source, value: value.value)
  }
  public func pairingStatus(_ invitation: Data, on lease: GatewayConnectionLease) async throws
    -> GatewayPairingReceipt<GatewayPairingStatus>
  {
    let (source, value): (AuthenticatedGatewaySession, GatewayPairingStatusDTO) = try await pairing(
      "pairings.get", params: PairingInvitation(invitationId: Array(invitation)),
      schema: "PairingInvitationParams", on: lease)
    return .init(source: source, value: value.value)
  }
  public func approvePairing(_ invitation: Data, deviceKey: Data, on lease: GatewayConnectionLease)
    async throws
    -> GatewayPairingReceipt<GatewayPairingApproval>
  {
    let (source, value): (AuthenticatedGatewaySession, GatewayPairingApprovalDTO) =
      try await pairing(
        "pairings.approve",
        params: PairingApprove(invitationId: Array(invitation), deviceKey: Array(deviceKey)),
        schema: "PairingsApproveParams", on: lease)
    return .init(source: source, value: value.value)
  }
  public func cancelPairing(_ invitation: Data, on lease: GatewayConnectionLease) async throws
    -> GatewayPairingReceipt<GatewayPairingStatus>
  {
    let (source, value): (AuthenticatedGatewaySession, GatewayPairingStatusDTO) = try await pairing(
      "pairings.cancel", params: PairingInvitation(invitationId: Array(invitation)),
      schema: "PairingInvitationParams", on: lease)
    return .init(source: source, value: value.value)
  }
  public func pendingPairings(on lease: GatewayConnectionLease) async throws
    -> GatewayPairingReceipt<[GatewayPairingStatus]>
  {
    let (source, value): (AuthenticatedGatewaySession, GatewayPairingPendingDTO) =
      try await pairing(
        "pairings.list", params: Empty(), schema: nil, on: lease)
    return .init(source: source, value: value.values)
  }
  func pairing<P: Encodable, R: Decodable>(
    _ method: String, params: P, schema: String?, on lease: GatewayConnectionLease
  ) async throws -> (AuthenticatedGatewaySession, R) {
    let source = try authenticatedSession(for: lease)
    guard let originalSocket = socket else { throw NessaGatewayError.disconnected }
    if let schema { try validateGatewayWire(JSONEncoder().encode(params), named: schema) }
    let value: R = try await request(
      method, params: params, expectedSocket: originalSocket, pairingSource: source)
    return (source, value)
  }
  private struct PairingCreate: Encodable { let enrollee: GatewayPairingEnrollee }
  private struct PairingInvitation: Encodable { let invitationId: [UInt8] }
  private struct PairingApprove: Encodable {
    let invitationId: [UInt8]
    let deviceKey: [UInt8]
  }

  private func openConnection(
    address: String, credential: String, instance: String, generation: Int
  ) async throws {
    let url = try Self.gatewayURL(address)
    try configureUploadEndpoint(address)
    imageCache = AttachmentImageCache(scope: address + "|" + instance + "|" + credential)
    let task = URLSession.shared.webSocketTask(with: url)
    task.maximumMessageSize = 1_048_576
    socket = task
    task.resume()
    reader = Task { [weak self] in
      do {
        while !Task.isCancelled {
          let message = try await task.receive()
          await self?.receive(message, task: task)
        }
      } catch { await self?.transportFailed(task: task, error: error) }
    }
    let challengeData = try await waitForChallenge()
    guard generation == connectionGeneration, socket === task else {
      throw NessaGatewayError.disconnected
    }
    let challenge = try JSONDecoder().decode(Challenge.self, from: challengeData)
    guard challenge.minVersion <= 1, challenge.maxVersion >= 1,
      challenge.expiresAtSeconds > Date().timeIntervalSince1970
    else { throw NessaGatewayError.incompatibleProtocol }
    let params = Authenticate(
      minVersion: 1, maxVersion: 1, nonce: challenge.nonce,
      credential: credential, client: .init(id: "nessa-ios"),
      surface: .init(kind: "panel", instance: instance))
    let result: GatewayReadyDTO = try await request(
      "connection.authenticate", params: params, expectedSocket: task)
    guard generation == connectionGeneration else { throw NessaGatewayError.disconnected }
    guard let lease = connectionLease else { throw NessaGatewayError.disconnected }
    authenticatedPublication = AuthenticatedGatewaySession(
      connection: lease, snapshot: result.snapshot)
    authenticated = true
    connectionScope = PhoneCacheScope(address: address, credential: credential, instance: instance)
  }
  private func configureUploadEndpoint(_ address: String) throws {
    let url = try Self.gatewayURL(address)
    var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
    components?.scheme = url.scheme == "wss" ? "https" : "http"
    components?.path = "/attachments"
    uploadURL = components?.url
  }
  /// Where a gateway at `address` is dialed. An address saved before the gateway's rename ends
  /// in `/session`; it stays the key of what the phone keeps for it, and is dialed at
  /// `/connection`.
  static func gatewayURL(_ address: String) throws -> URL {
    guard let url = URL(string: address), let scheme = url.scheme,
      ["ws", "wss"].contains(scheme), url.host != nil,
      ["/connection", "/session"].contains(url.path),
      url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
      scheme == "wss" || ["127.0.0.1", "[::1]", "::1"].contains(url.host ?? ""),
      var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
    else { throw NessaGatewayError.invalidAddress }
    components.path = "/connection"
    guard let dialed = components.url else { throw NessaGatewayError.invalidAddress }
    return dialed
  }

  /// A request on the live connection for a feature adapter in this module, its refusal kept
  /// with the gateway's code.
  func productRequest<P: Encodable, R: Decodable>(_ method: String, params: P) async throws -> R {
    try requireConnection()
    return try await request(method, params: params, preserveRefusal: true)
  }
  /// A request that makes something, under an id the gateway carries out only once. Asked again
  /// with the same `words` after no answer or a refusal, it carries the same id, so what was made
  /// the first time is answered instead of made twice.
  func productAction<P: Encodable, R: Decodable>(
    _ method: String, words: some Encodable, params: (String) -> P
  ) async throws -> R {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let key = method + String(decoding: try encoder.encode(words), as: UTF8.self)
    let id = requestIDs.id(for: key, now: .now)
    let answer: R = try await productRequest(method, params: params(id))
    requestIDs.succeeded(key)
    return answer
  }
  /// Throws while there is no live connection.
  func requireLiveConnection() throws { try requireConnection() }
  /// The methods the current session's Ready advertised; none while disconnected.
  var advertisedMethods: Set<String> {
    guard let publication = authenticatedPublication, publication.connection == connectionLease
    else { return [] }
    return Set(publication.snapshot.methods)
  }
  /// Which connection is current, so work begun on one can tell it has been replaced.
  var currentConnectionGeneration: Int { connectionGeneration }
  public func list() async throws -> NessaConversationList {
    try requireConnection()
    return try await request("sessions.list", params: Empty())
  }
  public func listArchived() async throws -> NessaConversationList {
    try requireConnection()
    struct Archived: Encodable { let archived = true }
    return try await request("sessions.list", params: Archived())
  }
  public func setArchived(_ archived: Bool, conversationID: String) async throws {
    try requireConnection()
    struct Archive: Encodable {
      let sessionId: String
      let requestId: String
    }
    let _: Ignored = try await request(
      archived ? "sessions.archive" : "sessions.unarchive",
      params: Archive(
        sessionId: conversationID, requestId: UUID().uuidString.lowercased()))
  }
  /// The payload of every event of one name from now on; ends with the connection. Listen before
  /// asking for what makes the gateway tell it, so nothing is missed.
  func events(_ name: String) -> AsyncStream<Data> {
    let (stream, continuation) = AsyncStream<Data>.makeStream()
    guard authenticated else {
      continuation.finish()
      return stream
    }
    let id = UUID()
    eventListeners.listen(name, id, continuation)
    continuation.onTermination = { [weak self] _ in Task { await self?.stopHearing(name, id) } }
    return stream
  }
  private func stopHearing(_ name: String, _ id: UUID) { eventListeners.leave(name, id) }
  public func waitingReviews() -> AsyncStream<WaitingReviews> {
    let (stream, continuation) = AsyncStream<WaitingReviews>.makeStream(
      bufferingPolicy: .bufferingNewest(1))
    // Without a connection, or with a feed this build cannot read, nothing is announced;
    // the stream ends at once.
    guard authenticated, !reviewsUnreadable else {
      continuation.finish()
      return stream
    }
    let id = UUID()
    reviewListeners[id] = continuation
    continuation.onTermination = { [weak self] _ in Task { await self?.stopListening(id) } }
    if let latestReviews { continuation.yield(latestReviews) }
    return stream
  }
  private func stopListening(_ id: UUID) { reviewListeners.removeValue(forKey: id) }
  /// Takes a `reviews.waitingChanged` announcement, checked against the gateway's
  /// PermissionReviewWaiting, as the new latest. False for any other event.
  ///
  /// A notice off that shape (a newer gateway, say) ends only the review feed: the
  /// connection and its chats are still sound, and each chat still shows its reviews once
  /// read.
  private func receiveReviews(_ name: String, payload: Data) -> Bool {
    guard name == "reviews.waitingChanged" else { return false }
    guard !reviewsUnreadable else { return true }
    guard (try? validateGatewayWire(payload, named: "PermissionReviewWaiting")) != nil,
      let reviews = try? JSONDecoder().decode(WaitingReviews.self, from: payload)
    else {
      reviewsUnreadable = true
      endReviews()
      return true
    }
    latestReviews = reviews
    for listener in reviewListeners.values { listener.yield(reviews) }
    return true
  }
  private func endReviews() {
    latestReviews = nil
    let listeners = reviewListeners.values
    reviewListeners.removeAll()
    for listener in listeners { listener.finish() }
  }
  public func channels() async throws -> [NessaChannel] {
    try requireConnection()
    struct After: Encodable { let after: String? }
    var channels: [NessaChannel] = []
    var after: String?
    var seen: Set<String> = []
    // Pages follow the cursor until the gateway says the list is complete. An unfinished
    // list must name where to go on, and a cursor seen before would go round for ever: both
    // are a broken answer, not a short list.
    while true {
      let params = After(after: after)
      try validateGatewayWire(JSONEncoder().encode(params), named: "ProjectsListParams")
      let dto: GatewayChannelPageDTO = try await request("projects.list", params: params)
      let page = dto.page
      channels += page.channels
      if page.complete { return channels }
      guard let cursor = page.cursor, seen.insert(cursor).inserted else {
        throw NessaGatewayError.invalidFrame
      }
      after = cursor
    }
  }
  public func agents() async throws -> [AgentProfile] {
    try requireConnection()
    let result: GatewayAgentListDTO = try await request("agents.list", params: Empty())
    return result.profiles
  }
  public func read(_ id: String) async throws -> NessaConversationView {
    try requireConnection()
    return try await request("sessions.get", params: ConversationID(sessionId: id))
  }
  public func readEarlier(
    _ id: String, before: NessaConversationPoint, after: NessaConversationPoint?
  ) async throws -> NessaEarlierPage? {
    try requireConnection()
    struct Params: Encodable {
      let sessionId: String
      let before: NessaConversationPoint
      let after: NessaConversationPoint?
    }
    do {
      let page: NessaEarlierPage = try await request(
        "sessions.getEarlier",
        params: Params(sessionId: id, before: before, after: after), preserveRefusal: true)
      guard page.conversationId == id else { throw NessaGatewayError.invalidFrame }
      return page
    } catch let refusal as GatewayProductRejection where refusal.code == "invalid_request" {
      // The gateway's history does not hold the point: what was read came from another one.
      return nil
    }
  }
  public func permissionReview(_ review: String, conversationID: String) async throws
    -> NessaPermission
  {
    try requireConnection()
    struct Range: Encodable {
      let sessionId: String
      let reviewId: String
      let offset: Int
      let maxBytes: Int
    }
    let permission: NessaPermission = try await readWaiting { offset, maxBytes in
      try await self.request(
        "reviews.read",
        params: Range(
          sessionId: conversationID, reviewId: review, offset: offset, maxBytes: maxBytes))
    }
    guard permission.review == review else { throw NessaGatewayError.invalidFrame }
    return permission
  }
  /// One range of what a waiting review or question asks.
  struct WaitingPiece: Decodable, Sendable {
    let offset: Int
    let totalBytes: Int
    let data: String
  }
  /// Reads what waits in ranges, as the gateway hands it out, and decodes the whole.
  func readWaiting<Detail: Decodable>(
    _ piece: (_ offset: Int, _ maxBytes: Int) async throws -> WaitingPiece
  ) async throws -> Detail {
    var whole = Data()
    var total: Int?
    repeat {
      let piece = try await piece(whole.count, Self.waitingPieceBytes)
      guard piece.offset == whole.count, total == nil || total == piece.totalBytes,
        piece.totalBytes <= Self.waitingMaxBytes, let bytes = Data(base64Encoded: piece.data),
        bytes.count <= Self.waitingPieceBytes, whole.count + bytes.count <= piece.totalBytes,
        !bytes.isEmpty || whole.count == piece.totalBytes
      else { throw NessaGatewayError.invalidFrame }
      total = piece.totalBytes
      whole.append(bytes)
    } while whole.count < total ?? 0
    return try JSONDecoder().decode(Detail.self, from: whole)
  }
  /// Reads a held file range by range (`artifacts.read`), handing each range to `sink` as it
  /// arrives and hashing as it goes, so the whole file is never held; once every range is in,
  /// its size and SHA-256 must be the ones named. A range the gateway is too busy to read is
  /// asked again after each of `heldFileBusyDelays`; past them the read fails.
  public func readHeldFile(
    _ file: NessaUploadedFile, conversationID: String,
    into sink: @escaping @Sendable (Data) throws -> Void
  ) async throws {
    try await readHeldFile(file, by: .chat(conversationID), into: sink)
  }
  /// Who names a held file to the gateway: a chat it is in, or an artifact it is a version of.
  enum FileHolder: Sendable { case chat(String), artifact(String) }
  func readHeldFile(
    _ file: NessaUploadedFile, by holder: FileHolder,
    into sink: @escaping @Sendable (Data) throws -> Void
  ) async throws {
    try requireConnection()
    guard file.size >= 0, file.size <= AttachmentReferences.maximumFileBytes,
      AttachmentReferences.digest(file.digest)
    else { throw HeldFileError.unavailable }
    struct Range: Encodable {
      var sessionId: String?
      var artifactId: String?
      let digest: String
      let mediaType: String
      let size: Int
      let offset: Int
      let maxBytes: Int
    }
    struct Piece: Decodable {
      let offset: Int
      let data: String
    }
    let (chat, artifact): (String?, String?) =
      switch holder {
      case .chat(let id): (id, nil)
      case .artifact(let id): (nil, id)
      }
    var hasher = SHA256()
    var received = 0
    var busy = 0
    while received < file.size {
      try Task.checkCancellation()
      let piece: Piece
      do {
        piece = try await request(
          "artifacts.read",
          params: Range(
            sessionId: chat, artifactId: artifact, digest: file.digest, mediaType: file.mimeType,
            size: file.size, offset: received, maxBytes: Self.heldFilePieceBytes),
          preserveRefusal: true)
      } catch let refusal as GatewayProductRejection {
        switch refusal.code {
        case "busy" where busy < Self.heldFileBusyDelays.count,
          "unavailable" where busy < Self.heldFileBusyDelays.count:
          try await Task.sleep(for: Self.heldFileBusyDelays[busy])
          busy += 1
          continue
        case "attachment_not_found", "artifact_not_found": throw HeldFileError.notHeld
        default: throw refusal
        }
      }
      busy = 0
      guard piece.offset == received, let bytes = Data(base64Encoded: piece.data),
        !bytes.isEmpty, bytes.count <= Self.heldFilePieceBytes,
        received + bytes.count <= file.size
      else { throw NessaGatewayError.invalidFrame }
      hasher.update(data: bytes)
      received += bytes.count
      try sink(bytes)
    }
    let digest = "sha256:" + hasher.finalize().map { String(format: "%02x", $0) }.joined()
    guard received == file.size, digest == file.digest else { throw HeldFileError.integrity }
  }
  /// The most one held-file range asks for: the schema's `ArtifactReadParams.maxBytes`.
  static let heldFilePieceBytes = 32 * 1024
  /// The waits before asking a busy range again, as the gateway's own client waits.
  static let heldFileBusyDelays: [Duration] = [.milliseconds(250), .milliseconds(500), .seconds(1)]
  /// The most one range read asks for, which is the gateway's own limit.
  private static let waitingPieceBytes = 32 * 1024
  /// The largest review read in full here. One past it (a tool input of many megabytes)
  /// shows no card on the phone and is answered on the Mac.
  private static let waitingMaxBytes = 4 * 1024 * 1024
  public func create(agent: String? = nil, model: String? = nil) async throws -> String {
    try await create(agent: agent, model: model, channel: nil)
  }
  public func create(agent: String?, model: String?, channel: String?) async throws -> String {
    try await create(
      .init(
        requestID: UUID().uuidString.lowercased(),
        conversationID: UUID().uuidString.lowercased(), agent: agent, model: model,
        channelID: channel))
  }
  public func create(_ intent: PreparedConversationCommand.Creation) async throws -> String {
    try requireConnection()
    if let commands {
      let binding = try currentCommandBinding()
      _ = try await commands.execute(.create(intent), binding: binding, transport: self)
      return intent.conversationID
    }
    let _: Created = try await request(
      "sessions.create",
      params: Create(
        sessionId: intent.conversationID, requestId: intent.requestID,
        agent: intent.agent, model: intent.model, projectId: intent.channelID,
        approvalMode: intent.freedom, base: intent.base))
    return intent.conversationID
  }
  public func pendingCommands() async throws -> [PreparedConversationCommand] {
    try requireConnection()
    guard let commands else { return [] }
    let binding = try currentCommandBinding()
    let result = try await commands.pending(binding)
    try requireCommandConnection(binding.connection, scope: binding.scope)
    return result
  }
  public func checkCommand(_ requestID: String) async throws -> ResolvedConversationCommand? {
    guard let commands else { throw NessaGatewayError.incompatibleProtocol }
    return try await commands.check(requestID, binding: currentCommandBinding(), transport: self)
  }
  public func retryCommand(_ requestID: String) async throws -> ResolvedConversationCommand {
    guard let commands else { throw NessaGatewayError.incompatibleProtocol }
    return try await commands.retry(requestID, binding: currentCommandBinding(), transport: self)
  }
  private func currentCommandBinding() throws -> JournaledGatewayCommands.Binding {
    try requireConnection()
    if let commandBindingError { throw commandBindingError }
    guard let binding = commandBinding else { throw PhoneCommandStoreError.unavailable }
    try requireCommandConnection(binding.connection, scope: binding.scope)
    return binding
  }
  public func dispatch(
    _ command: PreparedConversationCommand, connection: GatewayConnectionLease,
    scope: PhoneCacheScope
  ) async throws -> ConversationCommandAcknowledgment {
    try requireCommandConnection(connection, scope: scope)
    try command.validate()
    let acknowledgment: ConversationCommandAcknowledgment
    do {
      switch command {
      case .create(let value):
        let result: Created = try await request(
          "sessions.create",
          params: Create(
            sessionId: value.conversationID, requestId: value.requestID,
            agent: value.agent, model: value.model, projectId: value.channelID,
            approvalMode: value.freedom, base: value.base),
          preserveRefusal: true)
        acknowledgment = .created(result.sessionId)
      case .submit(let value):
        struct Submission: Decodable {
          enum Disposition: String, Decodable { case queued, injected, settled }
          let turnId: String
          let disposition: Disposition
        }
        let result: Submission = try await request(
          Self.sendMethod(joins: value.joins),
          params: Send(
            sessionId: value.conversationID, requestId: value.requestID,
            turnId: value.executionID, text: value.text, attachments: value.images,
            uploads: value.uploads, files: []),
          preserveRefusal: true)
        acknowledgment = .submitted(result.turnId)
      }
    } catch {
      let original = error
      if case .submit(let value) = command, Self.keptUnsure(error) {
        return .submitted(value.executionID)
      }
      if case .create(let value) = command, let code = (error as? GatewayProductRejection)?.code,
        let reason = Self.baseRefusal(code, of: value)
      {
        throw ConversationCommandRefusal(command: command, reason: reason)
      }
      guard let error = (error as? GatewayProductRejection)?.behavior ?? error as? NessaGatewayError
      else { throw original }
      // These codes are audited before effects. The journal additionally proves
      // this is the sole durable dispatch attempt, not a later uncertain retry.
      switch (command, error) {
      case (.create, .modelUnavailable):
        throw ConversationCommandRefusal(command: command, reason: .modelUnavailable)
      case (.create, .agentNotConfigured):
        throw ConversationCommandRefusal(command: command, reason: .agentNotConfigured)
      case (.submit, .imageInputUnsupported):
        throw ConversationCommandRefusal(command: command, reason: .imagesUnsupported)
      default: throw original
      }
    }
    // This is a factual acknowledgment of the original admitted command. The
    // journal owns its publication; navigation/lease retirement fences UI later.
    guard acknowledgment.validates(command) else { throw NessaGatewayError.invalidFrame }
    return acknowledgment
  }
  /// Why a creation's `base` was refused. Each refusal leaves nothing behind: a copy that fails
  /// is taken away. Without a base the same codes say nothing of what was already made.
  static func baseRefusal(_ code: String, of creation: PreparedConversationCommand.Creation)
    -> ConversationCommandRefusal.Reason?
  {
    guard creation.base != nil else { return nil }
    return switch code {
    case "branch_not_found": .branchNotFound
    case "folder_on_other_branch": .folderOnOtherBranch
    case "not_a_repository": .notARepository
    case "environment_unavailable": .copyNotMade
    case "environment_not_configured": .copiesNotOffered
    default: nil
    }
  }
  public func receipt(
    _ command: PreparedConversationCommand, connection: GatewayConnectionLease,
    scope: PhoneCacheScope
  ) async throws -> ConversationCommandReceipt {
    try requireCommandConnection(connection, scope: scope)
    try command.validate()
    struct Lookup: Encodable {
      let sessionId: String
      let ofRequestId: String
      let operation: String
      let turnId: String?
      let text: String?
      let attachments: [NessaStoredAttachment]?
      let uploads: [NessaUploadedFile]?
      let files: [String]?
      let agent: String?
      let model: String?
      /// A lookup repeats what the creation named, its project too.
      let projectId: String?
      let approvalMode: AgentFreedom?
      let base: WorkBase?
    }
    let lookup: Lookup
    switch command {
    case .create(let value):
      lookup = Lookup(
        sessionId: value.conversationID, ofRequestId: value.requestID,
        operation: "create", turnId: nil, text: nil, attachments: nil, uploads: nil,
        files: nil,
        agent: value.agent, model: value.model, projectId: value.channelID,
        approvalMode: value.freedom, base: value.base)
    case .submit(let value):
      lookup = Lookup(
        sessionId: value.conversationID, ofRequestId: value.requestID,
        operation: Self.sendOperation(joins: value.joins), turnId: value.executionID,
        text: value.text, attachments: value.images, uploads: value.uploads, files: [], agent: nil, model: nil,
        projectId: nil, approvalMode: nil, base: nil)
    }
    let result: ConversationCommandReceipt = try await request(
      "sessions.getReceipt", params: lookup)
    try requireCommandConnection(connection, scope: scope)
    do { _ = try result.acknowledgment(for: command) } catch {
      throw NessaGatewayError.invalidFrame
    }
    return result
  }
  private func requireCommandConnection(
    _ connection: GatewayConnectionLease, scope: PhoneCacheScope
  ) throws {
    try requireConnection()
    guard connectionLease == connection, connectionScope == scope else {
      throw NessaGatewayError.disconnected
    }
  }
  public func delete(_ conversationID: String) async throws {
    try requireConnection()
    struct Delete: Encodable {
      let sessionId: String
      let requestId: String
    }
    let _: Ignored = try await request(
      "sessions.delete",
      params: Delete(sessionId: conversationID, requestId: UUID().uuidString))
  }
  @discardableResult
  public func send(_ text: String, attachments: [DraftAttachment], conversationID: String)
    async throws -> String
  {
    try await send(
      text, attachments: attachments, conversationID: conversationID,
      identity: MessageCommandIdentity(), replyTo: nil)
  }
  public func send(
    _ text: String, attachments: [DraftAttachment], conversationID: String,
    identity: MessageCommandIdentity, replyTo: String?
  ) async throws -> String {
    try requireConnection()
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty,
      text.utf8.count <= 8192
    else {
      throw NessaGatewayError.rejected("Messages must contain text and fit within 8 KiB.")
    }
    try attachmentPolicy.validate(attachments)
    let generation = connectionGeneration
    let binding = commands == nil ? nil : try currentCommandBinding()
    if let binding,
      let existing = try await commands?.pending(binding).first(where: {
        if case .submit = $0 {
          return $0.conversationID == conversationID && $0.requestID != identity.requestID
        }
        return false
      })
    {
      throw CommandAdmissionBlocked(requestID: existing.requestID)
    }
    guard generation == connectionGeneration, !Task.isCancelled else {
      throw NessaGatewayError.disconnected
    }
    var images: [NessaStoredAttachment] = []
    var uploads: [NessaUploadedFile] = []
    for attachment in attachments {
      let stored = try await upload(attachment, conversationID: conversationID)
      if attachment.isImage {
        images.append(stored)
      } else {
        uploads.append(NessaUploadedFile(stored, name: attachment.name))
      }
      guard generation == connectionGeneration, !Task.isCancelled else {
        throw NessaGatewayError.disconnected
      }
    }
    guard images.reduce(0, { $0 + $1.size }) <= 10 * 1024 * 1024 else {
      throw NessaGatewayError.rejected("Uploaded images must total at most 10 MB.")
    }
    if let commands, let binding {
      let prepared = PreparedConversationCommand.submit(
        .init(
          requestID: identity.requestID,
          conversationID: conversationID, executionID: identity.executionID, text: text,
          images: images, uploads: uploads, replyTo: replyTo,
          joins: identity.joins))
      _ = try await commands.execute(prepared, binding: binding, transport: self)
      return identity.executionID
    }
    do {
      let _: Ignored = try await request(
        Self.sendMethod(joins: identity.joins),
        params: Send(
          sessionId: conversationID,
          requestId: identity.requestID, turnId: identity.executionID, text: text,
          attachments: images, uploads: uploads, files: []),
        preserveRefusal: true)
    } catch where Self.keptUnsure(error) {}
    return identity.executionID
  }
  private func upload(
    _ attachment: DraftAttachment, conversationID: String, scope: PhoneCacheScope? = nil
  ) async throws
    -> NessaStoredAttachment
  {
    struct Begin: Encodable {
      let sessionId: String
      let requestId: String
      let digest: String
      let mediaType: String
      let size: Int
    }
    struct Ticket: Decodable {
      let state: String
      let ticket: String?
      let expiresAtMs: Double?
      let digest: String?
      let mediaType: String?
      let size: Int?
    }
    let currentGeneration = connectionGeneration
    // A connection with no upload address (the Mac's native link) sends the
    // bytes in pieces over the session itself.
    let uploadEndpoint = uploadURL
    guard uploadEndpoint != nil || product != nil else { throw NessaGatewayError.disconnected }
    let digest =
      "sha256:" + SHA256.hash(data: attachment.data).map { String(format: "%02x", $0) }.joined()
    let result: Ticket = try await request(
      "attachments.beginUpload",
      params: Begin(
        sessionId: conversationID, requestId: UUID().uuidString.lowercased(), digest: digest,
        mediaType: attachment.mimeType, size: attachment.data.count), expectedScope: scope,
      expectedGeneration: currentGeneration)
    guard currentGeneration == connectionGeneration else { throw NessaGatewayError.disconnected }
    let image: NessaStoredAttachment
    if result.state == "stored", let digest = result.digest, let mediaType = result.mediaType,
      let size = result.size
    {
      image = NessaStoredAttachment(digest: digest, mimeType: mediaType, size: size)
    } else if result.state == "upload_required", let ticket = result.ticket,
      let expiry = result.expiresAtMs, expiry > Date().timeIntervalSince1970 * 1000
    {
      if let uploadEndpoint {
        image = try await AttachmentUploadTransport.put(
          attachment, ticket: ticket, url: uploadEndpoint)
      } else {
        image = try await writePieces(attachment, ticket: ticket, generation: currentGeneration)
      }
    } else {
      throw NessaGatewayError.invalidFrame
    }
    guard currentGeneration == connectionGeneration, !Task.isCancelled else {
      throw NessaGatewayError.disconnected
    }
    guard AttachmentReferences.digest(image.digest), image.size > 0,
      image.size <= AttachmentReferences.maximumFileBytes,
      AttachmentReferences.mediaType(image.mimeType)
    else { throw NessaGatewayError.invalidFrame }
    if attachment.isImage {
      guard AttachmentReferences.imageTypes.contains(image.mimeType), image.size <= 5 * 1024 * 1024
      else { throw NessaGatewayError.invalidFrame }
      if image.digest == digest, image.size == attachment.data.count,
        image.mimeType == attachment.mimeType
      {
        await imageCache?.store(attachment.data, digest: image.digest)
      }
    } else {
      guard image.digest == digest, image.size == attachment.data.count,
        image.mimeType == attachment.mimeType
      else { throw NessaGatewayError.invalidFrame }
    }
    guard currentGeneration == connectionGeneration, !Task.isCancelled else {
      throw NessaGatewayError.disconnected
    }
    return image
  }
  /// `attachments.writeUpload`: the bytes in order, one piece at a time, each at most
  /// the gateway's piece size. The last piece answers with the stored file.
  private func writePieces(_ attachment: DraftAttachment, ticket: String, generation: Int)
    async throws -> NessaStoredAttachment
  {
    struct Piece: Encodable {
      let ticket: String
      let offset: Int
      let data: String
      let last: Bool
    }
    struct Written: Decodable {
      let received: Int
      let digest: String?
      let mediaType: String?
      let size: Int?
    }
    let bytes = attachment.data
    var offset = 0
    while true {
      let end = min(offset + AttachmentPieces.maxBytes, bytes.count)
      let last = end == bytes.count
      let written: Written
      do {
        written = try await request(
          "attachments.writeUpload",
          params: Piece(
            ticket: ticket, offset: offset,
            data: bytes.subdata(in: offset..<end).base64EncodedString(), last: last),
          expectedGeneration: generation)
      } catch let rejection as GatewayProductRejection {
        throw AttachmentPieces.failure(rejection)
      }
      guard generation == connectionGeneration, !Task.isCancelled else {
        throw NessaGatewayError.disconnected
      }
      guard written.received == end else { throw NessaGatewayError.invalidFrame }
      if last {
        guard let digest = written.digest, let mediaType = written.mediaType,
          let size = written.size
        else { throw NessaGatewayError.invalidFrame }
        return NessaStoredAttachment(digest: digest, mimeType: mediaType, size: size)
      }
      offset = end
    }
  }
  public func answer(
    _ permission: NessaPermission, option: NessaPermission.Option, conversationID: String
  ) async throws {
    try requireConnection()
    let _: Ignored = try await request(
      "reviews.answer",
      params: Answer(
        sessionId: conversationID,
        requestId: UUID().uuidString, turnId: permission.executionId,
        reviewId: permission.review, permissionId: permission.permissionId, optionId: option.id))
  }
  public func follow(_ conversationID: String?, after: ConversationCursor? = nil) async throws
    -> AsyncThrowingStream<ConversationUpdate, Error>
  {
    let (stream, continuation) = AsyncThrowingStream<ConversationUpdate, Error>.makeStream(
      bufferingPolicy: .bufferingNewest(1))
    let token = UUID().uuidString
    continuation.onTermination = leavingFollow(token)
    if let conversationID {
      try await openFollow(
        token, method: "sessions.followView", params: .init(sessionId: conversationID),
        slot: "chat",
        reader: ChatFollowReader(
          conversationID: conversationID, shown: after, continuation: continuation))
    } else {
      try await openFollow(
        token, method: "sessions.followList", params: .init(), slot: "list",
        reader: ChatListFollowReader(continuation: continuation))
    }
    return stream
  }

  /// Begins one follow and waits until the gateway took it. A new one in a `slot` replaces the
  /// one there: the phone shows one list and one chat.
  func openFollow(
    _ token: String, method: String, params: GatewayFollowParams, slot: String? = nil,
    reader: any GatewayFollowReader
  ) async throws {
    try requireConnection()
    try Task.checkCancellation()
    let generation = connectionGeneration
    if let slot { for replaced in follows.holding(slot) { leaveFollow(replaced) } }
    follows.begin(token, method: method, params: params, slot: slot, reader: reader)
    do {
      try await askFollow(token)
      try Task.checkCancellation()
    } catch {
      if generation == connectionGeneration {
        leaveFollow(token, throwing: error)
        if let early = follows.earlyEnd(token) { throw early }
      }
      throw error
    }
    guard generation == connectionGeneration else { throw NessaGatewayError.disconnected }
    try follows.admit(token)
  }
  /// What a stream does when its reader lets go of it.
  func leavingFollow<Reason>(_ token: String) -> @Sendable (Reason) -> Void {
    { [weak self] _ in Task { await self?.leaveFollow(token) } }
  }
  private func askFollow(_ token: String) async throws {
    guard let ask = follows.ask(token) else { throw CancellationError() }
    try await askOnConnection(ask.method, params: ask.params)
  }
  private func askOnConnection<P: Encodable>(_ method: String, params: P) async throws {
    let generation = connectionGeneration
    do {
      let _: Ignored = try await request(method, params: params, preserveRefusal: true)
    } catch where Self.unanswered(error) {
      if generation == connectionGeneration { close(NessaGatewayError.timeout) }
      throw NessaGatewayError.timeout
    }
  }
  private static func unanswered(_ error: any Error) -> Bool {
    if case NessaGatewayError.timeout = error { return true }
    return NativeProductLinkFailure.kind(error) == .timedOut
  }
  func leaveFollow(_ token: String, throwing error: (any Error)? = nil) {
    if let followID = follows.leave(token, throwing: error) { stopFollow(followID) }
  }
  private func stopFollow(_ followID: String) {
    let generation = connectionGeneration
    struct Stop: Encodable { let followId: String }
    Task {
      guard generation == self.connectionGeneration, self.authenticated else { return }
      try? await self.askOnConnection("follows.stop", params: Stop(followId: followID))
    }
  }
  private func hearFollow(_ name: String, payload: Data) {
    switch follows.receive(name, payload: payload) {
    case .other, .taken: return
    case .stop(let followID): stopFollow(followID)
    case .again(let token, let pause):
      Task {
        try? await Task.sleep(for: pause)
        guard self.follows.holds(token) else { return }
        do { try await self.askFollow(token) } catch { self.leaveFollow(token, throwing: error) }
      }
    }
  }
  public func disconnect() { close(NessaGatewayError.disconnected) }
  private func close(_ error: Error) {
    authenticatedPublication = nil
    connectionLease = nil
    connectionScope = nil
    commandBinding = nil
    commandBindingError = nil
    connectionGeneration += 1
    authenticated = false
    reader?.cancel()
    reader = nil
    if let product {
      _ = beginProductDrain(product)
      self.product = nil
    }
    socket?.cancel(with: .goingAway, reason: nil)
    socket = nil
    follows.finishAll(error)
    eventListeners.finishAll()
    endReviews()
    reviewsUnreadable = false
    failPending(error)
    challenge = nil
  }
  private func requireConnection() throws {
    guard authenticated, product != nil || socket != nil else {
      throw NessaGatewayError.disconnected
    }
  }
  private func awaitProductDrain() async throws {
    while let (id, draining) = productDrains.first {
      var observation = await draining.task.value
      if !observation.released {
        // Retry observation on that same physical owner; no filesystem probe or
        // diagnostic classification can clear its release barrier.
        observation = await draining.exchange.close()
      }
      guard observation.released else {
        throw observation.failure ?? NessaGatewayError.disconnected
      }
      productDrains.removeValue(forKey: id)
    }
  }
  private func beginProductDrain(_ exchange: any GatewayProductExchange)
    -> Task<GatewayProductCloseObservation, Never>
  {
    let id = ObjectIdentifier(exchange)
    if let existing = productDrains[id] { return existing.task }
    exchange.requestClose()
    let task = Task.detached { await exchange.close() }
    productDrains[id] = .init(exchange: exchange, task: task)
    return task
  }
  private func waitForChallenge() async throws -> Data {
    if let challenge { return challenge }
    let generation = connectionGeneration
    return try await withCheckedThrowingContinuation { continuation in
      challengeWaiter = continuation
      Task {
        try? await Task.sleep(for: .seconds(5))
        self.expireChallenge(generation)
      }
    }
  }
  private func expireChallenge(_ generation: Int) {
    guard generation == connectionGeneration else { return }
    challengeWaiter?.resume(throwing: NessaGatewayError.timeout)
    challengeWaiter = nil
  }
  private func request<P: Encodable, R: Decodable>(
    _ method: String, params: P,
    id: String = UUID().uuidString, expectedSocket: URLSessionWebSocketTask? = nil,
    pairingSource: AuthenticatedGatewaySession? = nil, preserveRefusal: Bool = false,
    expectedScope: PhoneCacheScope? = nil, expectedGeneration: Int? = nil
  ) async throws -> R {
    guard expectedScope == nil || expectedScope == connectionScope,
      expectedGeneration == nil || expectedGeneration == connectionGeneration
    else { throw NessaGatewayError.disconnected }
    if let product, expectedSocket == nil, pairingSource == nil {
      // Native admission and its ticket are the sole response/deadline owners.
      let response = try await product.request(
        method: method, parameters: JSONEncoder().encode(params))
      return try JSONDecoder().decode(R.self, from: productPayload(response))
    }
    guard let socket, expectedSocket == nil || socket === expectedSocket else {
      throw NessaGatewayError.disconnected
    }
    let data = try JSONEncoder().encode(
      Request(type: "req", id: id, method: method, params: params))
    // Before admission cancellation proves no dispatch. After admission the existing
    // response/timeout/close owner completes it, even when the caller is cancelled.
    if pairingSource != nil { try Task.checkCancellation() }
    do {
      let payload: Data = try await withCheckedThrowingContinuation { continuation in
        pending[id] = PendingRequest(
          continuation: continuation, strictEnvelope: pairingSource != nil,
          failure: { code, message, details in
            if preserveRefusal {
              return PhoneSocketRefusal.error(code: code, message: message, details: details)
            }
            if pairingSource != nil, let code, let message {
              return GatewayPairingRejection(code: code, diagnostic: message, details: details)
            }
            return GatewayFailureDTO.failure(code: code, message: message)
          })
        Task {
          do { try await socket.send(.string(String(decoding: data, as: UTF8.self))) } catch {
            self.expire(id, error: error)
          }
        }
        timeouts[id] = Task {
          do { try await Task.sleep(for: .seconds(30)) } catch { return }
          self.expire(id, error: NessaGatewayError.timeout)
        }
      }
      // The waiter has settled. Testing can hold this ordering before decode/publication.
      if pairingSource != nil, let pairingAccepted { await pairingAccepted() }
      // No current-lease or cancellation fence: this is an accepted historical receipt.
      return try JSONDecoder().decode(R.self, from: payload)
    } catch {
      if let pairingSource {
        // Wire grammar has one application failure; transport and owner codes stay intact.
        let underlying: any Error = error is DecodingError ? NessaGatewayError.invalidFrame : error
        throw GatewayPairingOperationFailure(source: pairingSource, underlying: underlying)
      }
      throw error
    }
  }
  private func productPayload(_ data: Data) throws -> Data {
    // Rust validated the canonical envelope and correlated its UInt64 transport
    // ID. Swift decodes only the application payload and published failure code.
    guard let frame = try JSONSerialization.jsonObject(with: data) as? [String: Any],
      let ok = frame["ok"] as? Bool
    else { throw NessaGatewayError.invalidFrame }
    if ok {
      guard let payload = frame["payload"] else { throw NessaGatewayError.invalidFrame }
      return try JSONSerialization.data(withJSONObject: payload, options: .fragmentsAllowed)
    }
    guard let error = frame["error"] as? [String: Any],
      let code = error["code"] as? String, let message = error["message"] as? String
    else { throw NessaGatewayError.invalidFrame }
    let details = try error["details"].map {
      try JSONSerialization.data(withJSONObject: $0, options: .fragmentsAllowed)
    }
    throw GatewayProductRejection(
      code: code, diagnostic: message, details: details,
      behavior: GatewayFailureDTO.failure(code: code, message: message))
  }
  private func receiveProduct(_ batch: [Data], generation: Int) {
    do {
      guard generation == connectionGeneration else { return }
      for data in batch {
        guard let frame = try JSONSerialization.jsonObject(with: data) as? [String: Any],
          let name = frame["event"] as? String, let payload = frame["payload"]
        else { throw NessaGatewayError.invalidFrame }
        let bytes = try JSONSerialization.data(withJSONObject: payload, options: .fragmentsAllowed)
        if receiveReviews(name, payload: bytes) || eventListeners.tell(name, payload: bytes) {
          continue
        }
        hearFollow(name, payload: bytes)
      }
    } catch { if generation == connectionGeneration { close(error) } }
  }
  private func productFailed(_ error: Error, generation: Int) {
    if generation == connectionGeneration { close(error) }
  }
  private func expire(_ id: String, error: Error) {
    timeouts.removeValue(forKey: id)?.cancel()
    pending.removeValue(forKey: id)?.continuation.resume(throwing: error)
  }
  private func receive(_ message: URLSessionWebSocketTask.Message, task: URLSessionWebSocketTask) {
    guard socket === task else { return }
    let data: Data
    switch message {
    case .string(let text): data = Data(text.utf8)
    case .data(let bytes): data = bytes
    @unknown default: return
    }
    do {
      let object: Any
      do { object = try JSONSerialization.jsonObject(with: data) } catch {
        throw NessaGatewayError.invalidFrame
      }
      guard let frame = object as? [String: Any] else { throw NessaGatewayError.invalidFrame }
      if pending.values.contains(where: { $0.strictEnvelope }) {
        guard let kind = frame["type"] as? String, kind == "res" || kind == "event" else {
          throw NessaGatewayError.invalidFrame
        }
      }
      if frame["type"] as? String == "res" {
        guard let id = frame["id"] as? String, !id.isEmpty else {
          throw NessaGatewayError.invalidFrame
        }
      }
      let strict: GatewayPairingEnvelope?
      if let id = frame["id"] as? String, pending[id]?.strictEnvelope == true {
        strict = try JSONDecoder().decode(GatewayPairingEnvelope.self, from: data)
      } else {
        strict = nil
      }
      if frame["type"] as? String == "event", frame["event"] as? String == "connection.challenged",
        let payload = frame["payload"]
      {
        let bytes = try JSONSerialization.data(withJSONObject: payload)
        challenge = bytes
        challengeWaiter?.resume(returning: bytes)
        challengeWaiter = nil
      } else if frame["type"] as? String == "res", let id = frame["id"] as? String,
        let waiter = pending.removeValue(forKey: id)
      {
        timeouts.removeValue(forKey: id)?.cancel()
        do {
          if frame["ok"] as? Bool == true {
            let payload = try JSONSerialization.data(
              withJSONObject: frame["payload"] ?? [:], options: .fragmentsAllowed)
            waiter.continuation.resume(returning: payload)
          } else {
            let error = frame["error"] as? [String: Any]
            let details = try error?["details"].map {
              try JSONSerialization.data(withJSONObject: $0, options: .fragmentsAllowed)
            }
            let failure = waiter.failure(
              strict?.rejection?.code ?? error?["code"] as? String,
              strict?.rejection?.diagnostic ?? error?["message"] as? String, details)
            waiter.continuation.resume(throwing: failure)
          }
        } catch {
          waiter.continuation.resume(throwing: error)
        }
      } else if frame["type"] as? String == "event", let name = frame["event"] as? String,
        let payload = frame["payload"]
      {
        let bytes = try JSONSerialization.data(withJSONObject: payload)
        if receiveReviews(name, payload: bytes) || eventListeners.tell(name, payload: bytes) {
          return
        }
        hearFollow(name, payload: bytes)
      }
    } catch { close(error) }
  }
  private func transportFailed(task: URLSessionWebSocketTask, error: Error) {
    guard socket === task else { return }
    // Preserve certificate and transport outcomes for the recovery policy.
    close((error as? URLError) ?? NessaGatewayError.disconnected)
  }
  private func failPending(_ error: Error) {
    for timeout in timeouts.values { timeout.cancel() }
    timeouts.removeAll()
    for waiter in pending.values { waiter.continuation.resume(throwing: error) }
    pending.removeAll()
    challengeWaiter?.resume(throwing: error)
    challengeWaiter = nil
  }
  /// A message that joins the running turn is its own call, and its receipt is kept as one.
  private static func sendMethod(joins: Bool) -> String {
    joins ? "sessions.steer" : "sessions.send"
  }
  /// The gateway kept the message; only whether the agent took it in is unknown.
  private static func keptUnsure(_ error: any Error) -> Bool {
    (error as? GatewayProductRejection)?.code == PhoneSendAnswer.unsureWhetherJoined
  }
  private static func sendOperation(joins: Bool) -> String { joins ? "steer" : "submit" }
  public func send(_ intent: PhoneSendIntent) async -> PhoneSendAnswer {
    await send(intent, scope: nil)
  }
  fileprivate func send(_ intent: PhoneSendIntent, scope: PhoneCacheScope?) async -> PhoneSendAnswer
  {
    struct Body: Encodable {
      let sessionId: String
      let requestId: String
      let turnId: String
      let text: String
      let attachments: [NessaStoredAttachment]
      let uploads: [NessaUploadedFile]
      let files: [String]
    }
    let payload = await phoneDecode(
      Self.sendMethod(joins: intent.joins),
      params: Body(
        sessionId: intent.conversationID, requestId: intent.commandID,
        turnId: intent.turnID, text: intent.text, attachments: intent.images,
        uploads: intent.uploads, files: []),
      as: PhoneWireReceipt.self, scope: scope)
    return phoneSendAnswer(payload, turnID: intent.turnID)
  }
  public func lookup(_ intent: PhoneSendIntent) async -> PhoneLookupAnswer {
    await lookup(intent, scope: nil)
  }
  fileprivate func lookup(_ intent: PhoneSendIntent, scope: PhoneCacheScope?) async
    -> PhoneLookupAnswer
  {
    struct Body: Encodable {
      let sessionId: String
      let ofRequestId: String
      let operation: String
      let turnId: String
      let text: String
      let attachments: [NessaStoredAttachment]
      let uploads: [NessaUploadedFile]
      let files: [String]
    }
    let payload = await phoneDecode(
      "sessions.getReceipt",
      params: Body(
        sessionId: intent.conversationID, ofRequestId: intent.commandID,
        operation: Self.sendOperation(joins: intent.joins), turnId: intent.turnID,
        text: intent.text, attachments: intent.images,
        uploads: intent.uploads, files: []),
      as: PhoneWireLookup.self, scope: scope)
    return phoneLookupAnswer(payload, requestID: intent.commandID)
  }
  public func uploadPhoneAttachment(_ attachment: DraftAttachment, conversationID: String)
    async throws
    -> NessaStoredAttachment
  {
    try await upload(attachment, conversationID: conversationID)
  }
  fileprivate func uploadPhoneAttachment(
    _ attachment: DraftAttachment, conversationID: String, scope: PhoneCacheScope
  ) async throws -> NessaStoredAttachment {
    return try await upload(attachment, conversationID: conversationID, scope: scope)
  }
  public func phoneStop(conversationID: String, requestID: String, executionID: String) async
    -> PhoneSendAnswer
  {
    await phoneStop(
      conversationID: conversationID, requestID: requestID, executionID: executionID, scope: nil)
  }
  fileprivate func phoneStop(
    conversationID: String, requestID: String, executionID: String, scope: PhoneCacheScope?
  ) async -> PhoneSendAnswer {
    struct Body: Encodable {
      let sessionId: String
      let requestId: String
      let turnId: String
    }
    let payload = await phoneDecode(
      "turns.stop",
      params: Body(
        sessionId: conversationID, requestId: requestID, turnId: executionID),
      as: PhoneWireReceipt.self, scope: scope)
    return phoneSendAnswer(payload, turnID: executionID)
  }
  public func phoneLookupStop(conversationID: String, requestID: String, executionID: String) async
    -> PhoneLookupAnswer
  {
    await phoneLookupStop(
      conversationID: conversationID, requestID: requestID, executionID: executionID, scope: nil)
  }
  fileprivate func phoneLookupStop(
    conversationID: String, requestID: String, executionID: String, scope: PhoneCacheScope?
  ) async -> PhoneLookupAnswer {
    struct Body: Encodable {
      let sessionId: String
      let ofRequestId: String
      let operation: String
      let turnId: String
    }
    let payload = await phoneDecode(
      "sessions.getReceipt",
      params: Body(
        sessionId: conversationID, ofRequestId: requestID, operation: "stop",
        turnId: executionID),
      as: PhoneWireLookup.self, scope: scope)
    return phoneLookupAnswer(payload, requestID: requestID)
  }
  private struct PhoneWireReceipt: Decodable {
    let turnId: String
    let disposition: String
  }
  private struct PhoneWireLookup: Decodable {
    let found: Bool
    let ofRequestId: String
    let stage: String?
    let outcome: String?
  }
  private enum PhoneDecoded<Value> {
    case value(Value)
    case refused(String)
    case lost
    case broken
  }
  private func phoneDecode<P: Encodable, R: Decodable>(
    _ method: String, params: P, as type: R.Type, scope: PhoneCacheScope? = nil
  ) async -> PhoneDecoded<R> {
    do {
      _ = type
      return .value(
        try await request(method, params: params, preserveRefusal: true, expectedScope: scope))
    } catch let rejection as GatewayProductRejection {
      return rejection.code.isEmpty ? .broken : .refused(rejection.code)
    } catch is DecodingError {
      return .broken
    } catch let error as NessaGatewayError {
      switch error {
      case .revoked(let code): return .refused(code)
      case .invalidFrame: return .broken
      default: return .lost
      }
    } catch {
      return .lost
    }
  }
  private func phoneSendAnswer(
    _ payload: PhoneDecoded<PhoneWireReceipt>, turnID: String
  ) -> PhoneSendAnswer {
    switch payload {
    case .lost: return .lost
    case .broken: return .broken
    case .refused(let code): return .refused(code)
    case .value(let receipt):
      guard receipt.turnId == turnID else { return .broken }
      switch receipt.disposition {
      case "queued": return .receipt(.queued)
      case "injected": return .receipt(.injected)
      case "settled": return .receipt(.settled)
      default: return .broken
      }
    }
  }
  private func phoneLookupAnswer(
    _ payload: PhoneDecoded<PhoneWireLookup>, requestID: String
  ) -> PhoneLookupAnswer {
    switch payload {
    case .lost: return .lost
    case .broken: return .broken
    case .refused(let code): return .refused(code)
    case .value(let result):
      guard result.ofRequestId == requestID else { return .broken }
      if !result.found {
        return result.stage == nil && result.outcome == nil ? .notFound : .broken
      }
      guard let stage = result.stage else { return .broken }
      return .found(stage: stage, effect: result.outcome)
    }
  }
  private struct Empty: Encodable {}
  private struct Ignored: Decodable {}
  private struct Challenge: Decodable {
    let minVersion: Int
    let maxVersion: Int
    let nonce: String
    let expiresAtSeconds: Double
  }
  private struct Authenticate: Encodable {
    let minVersion: Int
    let maxVersion: Int
    let nonce: String
    let credential: String
    let client: Client
    let surface: Surface
    struct Client: Encodable { let id: String }
    struct Surface: Encodable {
      let kind: String
      let instance: String
    }
  }
  private struct Request<P: Encodable>: Encodable {
    let type: String
    let id: String
    let method: String
    let params: P
  }
  private struct ConversationID: Encodable { let sessionId: String }
  private struct Create: Encodable {
    let sessionId: String
    let requestId: String
    let agent: String?
    let model: String?
    /// Left out for a chat in no channel.
    let projectId: String?
    let approvalMode: AgentFreedom?
    let base: WorkBase?
  }
  private struct Created: Decodable { let sessionId: String }
  private struct Send: Encodable {
    let sessionId: String
    let requestId: String
    let turnId: String
    let text: String
    let attachments: [NessaStoredAttachment]
    let uploads: [NessaUploadedFile]
    let files: [String]
  }
  private struct Answer: Encodable {
    let sessionId: String
    let requestId: String
    let turnId: String
    let reviewId: String
    let permissionId: String
    let optionId: String
  }
}

extension NessaGatewayClient: PhoneProductTransportFactory {
  nonisolated func transport(for scope: PhoneCacheScope) -> any PhoneProductTransport {
    ScopedPhoneProductTransport(client: self, scope: scope)
  }
}
private struct ScopedPhoneProductTransport: PhoneProductTransport {
  let client: NessaGatewayClient
  let scope: PhoneCacheScope
  func send(_ intent: PhoneSendIntent) async -> PhoneSendAnswer {
    await client.send(intent, scope: scope)
  }
  func lookup(_ intent: PhoneSendIntent) async -> PhoneLookupAnswer {
    await client.lookup(intent, scope: scope)
  }
  func uploadPhoneAttachment(_ attachment: DraftAttachment, conversationID: String) async throws
    -> NessaStoredAttachment
  {
    try await client.uploadPhoneAttachment(attachment, conversationID: conversationID, scope: scope)
  }
  func phoneStop(conversationID: String, requestID: String, executionID: String) async
    -> PhoneSendAnswer
  {
    await client.phoneStop(
      conversationID: conversationID, requestID: requestID, executionID: executionID, scope: scope)
  }
  func phoneLookupStop(conversationID: String, requestID: String, executionID: String) async
    -> PhoneLookupAnswer
  {
    await client.phoneLookupStop(
      conversationID: conversationID, requestID: requestID, executionID: executionID, scope: scope)
  }
}

extension NessaGatewayClient: LinkedProductConnecting {
  /// The paired Mac's product session, over its native link. The link carries
  /// no HTTP, so attachments go up in pieces over the session (`attachments.writeUpload`).
  func connectLinked(_ exchange: any GatewayProductExchange, scope: PhoneCacheScope)
    async throws -> GatewayConnectionLease
  {
    try await connectProduct(exchange, uploads: nil, scope: scope)
  }
  func drainLinked() async throws { try await awaitProductDrain() }
}
