import Foundation

/// Finds desktops announcing on the local network. Behind a port so the
/// network side is injected.
public protocol GatewayFinding: Sendable {
  /// The desktops heard within `seconds`, each with a numeric address.
  func find(within seconds: Double) async -> [FoundGateway]
}

/// Keeps the desktops this phone is linked to.
public protocol LinkedDesktopStoring: Sendable {
  func load() async throws -> [LinkedDesktop]
  /// Append `desktop`, or replace the kept entry with the same `id`.
  func save(_ desktop: LinkedDesktop) async throws
  /// Forget the kept desktop with `id`; other kept desktops stay.
  func remove(_ id: UUID) async throws
  /// Keep what `reach` says with the kept desktop `id`, in one step: a desktop
  /// forgotten since is left as it is.
  func remember(_ reach: DesktopReach, for id: UUID) async throws
  /// Keep `gatewayID` learned at the product session handshake with the kept
  /// desktop `id`, in one step: a desktop forgotten since is left as it is.
  func bind(gatewayID: String, for id: UUID) async throws
  /// Update `address` and/or `relay` on the kept desktop `id`, in one step:
  /// nil parameters keep the existing value, and a forgotten desktop is left as it is.
  func update(address: String?, relay: String?, for id: UUID) async throws
}

/// Prepares the private directory a desktop's native state lives in.
public protocol LinkedDesktopLocating: Sendable {
  func prepare(id: UUID, address: String) async throws -> RetainedSessionLocation
  /// Remove what pairing left for `id`.
  func discard(id: UUID) async
}

/// Pairs this phone with a desktop by the code the desktop shows, then reads
/// the chats that desktop shares with it. The phone never decides access:
/// the gateway checks the code, the owner approves on the desktop, and every
/// read is checked again there.
public actor DesktopLinking {
  private let finder: any GatewayFinding
  private let store: any LinkedDesktopStoring
  private let locations: any LinkedDesktopLocating
  private let sessions: any RetainedSessionFactory
  private let pause: @Sendable (Double) async throws -> Void
  private let now: @Sendable () -> UInt64
  /// Milliseconds on a clock that never jumps, for timing the wait.
  private let elapsed: @Sendable () -> UInt64
  /// How long a desktop has to answer the search.
  public let findSeconds: Double
  /// How often the desktop is asked whether the owner approved.
  public let statusSeconds: Double
  /// How long this phone waits for the owner, timed on this phone's clock
  /// alone. The code's own expiry is the desktop's to judge: it ends the
  /// enrollment as expired, so no deadline set by its clock is compared here.
  public let approvalSeconds: Double
  /// Reads under way per desktop, and who waits for them to finish before
  /// that desktop's directory is removed.
  private var reads: [UUID: Int] = [:]
  private var drained: [UUID: [CheckedContinuation<Void, Never>]] = [:]
  /// Desktops forgotten on this phone: no new read opens their directory.
  private var forgotten: Set<UUID> = []
  /// Desktops a read could not close cleanly: a native worker may still be
  /// writing there, so their directory is left in place.
  private var unclean: Set<UUID> = []
  /// Previous desktops being retired after a new pairing returned.
  private var retiring: [UUID: Task<Void, Never>] = [:]

  public init(
    finder: any GatewayFinding, store: any LinkedDesktopStoring,
    locations: any LinkedDesktopLocating, sessions: any RetainedSessionFactory,
    pause: @escaping @Sendable (Double) async throws -> Void = {
      try await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000))
    },
    now: @escaping @Sendable () -> UInt64 = {
      UInt64(Date().timeIntervalSince1970 * 1_000)
    },
    elapsed: @escaping @Sendable () -> UInt64 = {
      DispatchTime.now().uptimeNanoseconds / 1_000_000
    },
    findSeconds: Double = 3, statusSeconds: Double = 2, approvalSeconds: Double = 900
  ) {
    self.finder = finder
    self.store = store
    self.locations = locations
    self.sessions = sessions
    self.pause = pause
    self.now = now
    self.elapsed = elapsed
    self.findSeconds = findSeconds
    self.statusSeconds = statusSeconds
    self.approvalSeconds = approvalSeconds
  }

  public func linked() async throws -> [LinkedDesktop] { try await store.load() }

  /// The desktops on this network.
  public func find() async -> [FoundGateway] {
    await finder.find(within: findSeconds)
  }

  /// Pair with `gateway` using `code`. `progress` hears when the code was
  /// accepted and the owner's approval is awaited. Returns once the desktop
  /// issued this phone its read access; throws a `DesktopLinkFailure`.
  public func link(
    code: String, with gateway: FoundGateway,
    progress: @Sendable (DesktopLinkPhase) async -> Void = { _ in }
  ) async throws -> LinkedDesktop {
    guard let symbols = OrbCode.parse(code) else { throw DesktopLinkFailure.wrongCode }
    let formatted = OrbCode.format(symbols)
    return try await pair(
      with: gateway, relay: nil, nativeKey: nil, audience: gateway.gateway, progress: progress
    ) { session in
      (try await session.enroll(code: formatted), .approving(gateway))
    }
  }

  /// Introduce this phone, signed in to `cloud`, to `mac`, a Mac the same
  /// account lists, then wait for its owner exactly as a code pairing does.
  /// `progress` hears the fingerprint to compare once the Mac took the
  /// introduction. Throws a `DesktopLinkFailure`.
  public func introduce(
    to mac: CloudMac, deviceName: String, through cloud: any NessaCloudAccountPort,
    progress: @Sendable (DesktopLinkPhase) async -> Void = { _ in }
  ) async throws -> LinkedDesktop {
    let gateway = mac.gateway
    do {
      return try await pair(
        with: gateway, relay: mac.relay, nativeKey: mac.id, audience: nil, progress: progress
      ) { session in
        let introduction = try await cloud.introduce(mac, deviceName: deviceName, on: session)
        return (introduction.receipt, .confirming(gateway, fingerprint: introduction.fingerprint))
      }
    } catch DesktopLinkFailure.wrongCode {
      // No code takes part here: the Mac refused without saying why.
      throw DesktopLinkFailure.introductionRefused(.unavailable)
    }
  }

  /// Open a fresh directory for `gateway`, start pairing on it with `start`,
  /// wait for the owner, and keep the desktop once it issued read access.
  /// `start` answers the first receipt and the phase announced while the
  /// owner decides.
  private func pair(
    with gateway: FoundGateway, relay: String?, nativeKey: String?, audience: String?,
    progress: @Sendable (DesktopLinkPhase) async -> Void,
    start: (any RetainedSession) async throws -> (RetainedEnrollmentReceipt, DesktopLinkPhase)
  ) async throws -> LinkedDesktop {
    let id = UUID()
    let session: any RetainedSession
    do {
      let location = try await locations.prepare(id: id, address: gateway.address)
      session = try await sessions.open(location.relaying(relay))
    } catch {
      await locations.discard(id: id)
      throw Self.failure(error)
    }
    let desktop: LinkedDesktop
    do {
      let (first, approving) = try await start(session)
      desktop = try await enroll(
        session, first: first, approving: approving, id: id, gateway: gateway, relay: relay,
        nativeKey: nativeKey, audience: audience, progress: progress)
    } catch {
      await abandon(session, id: id)
      throw Self.failure(error)
    }
    let closed = (try? await session.close()) != nil
    if !closed { unclean.insert(id) }
    do {
      // A pairing cancelled on this phone keeps nothing, even once approved.
      try Task.checkCancellation()
      let existing = (try? await store.load()) ?? []
      try await store.save(desktop)
      // Pairing appends; retire only an earlier record for the same Mac
      // (matching nativeKey), so pairing a second Mac keeps the first intact.
      if let key = desktop.nativeKey, !key.isEmpty {
        for previous in existing where previous.id != desktop.id && previous.nativeKey == key {
          try? await store.remove(previous.id)
          forgotten.insert(previous.id)
          retiring[previous.id] = Task {
            await self.retire(previous.id)
            self.retiring[previous.id] = nil
          }
        }
      }
      return desktop
    } catch {
      if closed { await locations.discard(id: id) }
      throw error is CancellationError ? Self.failure(error) : DesktopLinkFailure.storage
    }
  }

  /// Close a session that pairing gives up on, and remove its directory once
  /// nothing native is left writing to it.
  private func abandon(_ session: any RetainedSession, id: UUID) async {
    if (try? await session.close()) != nil { await locations.discard(id: id) }
  }

  private static let maxTransientPollFailures = 3

  private func enroll(
    _ session: any RetainedSession, first: RetainedEnrollmentReceipt,
    approving: DesktopLinkPhase, id: UUID, gateway: FoundGateway, relay: String?,
    nativeKey: String?, audience: String?,
    progress: @Sendable (DesktopLinkPhase) async -> Void
  ) async throws -> LinkedDesktop {
    let deadline = elapsed() + UInt64(approvalSeconds * 1_000)
    var receipt = first
    var announced = false
    var transientFailures = 0
    while true {
      try Task.checkCancellation()
      if let failure = Self.ended(receipt) { throw failure }
      if receipt.phase == .active, let receiver = receipt.receiver, !receiver.isEmpty {
        var fingerprint: String?
        if case .confirming(_, let heard) = approving { fingerprint = heard }
        return LinkedDesktop(
          id: id, name: gateway.name, gateway: gateway.gateway, address: gateway.address,
          receiver: receiver, linkedAtMs: now(), relay: relay, fingerprint: fingerprint,
          nativeKey: nativeKey, audience: audience)
      }
      if !announced, receipt.phase != .pending {
        announced = true
        await progress(approving)
      }
      if elapsed() >= deadline { throw DesktopLinkFailure.expired }
      try await pause(statusSeconds)
      let status: RetainedStatus
      do {
        status = try await session.status()
      } catch {
        let mapped = Self.failure(error)
        if Self.isTransientPollFailure(mapped), transientFailures < Self.maxTransientPollFailures {
          transientFailures += 1
          continue
        }
        throw error
      }
      if let failure = status.failure, status.receipt == nil {
        let mapped = Self.enrollmentFailure(failure)
        if Self.isTransientPollFailure(mapped), transientFailures < Self.maxTransientPollFailures {
          transientFailures += 1
          continue
        }
        throw mapped
      }
      transientFailures = 0
      if let next = status.receipt { receipt = next }
    }
  }

  private static func isTransientPollFailure(_ failure: DesktopLinkFailure) -> Bool {
    failure == .unreachable || failure == .away
  }

  /// Forget one linked desktop on this phone. Access itself is revoked on
  /// the desktop, in Settings › Linked devices.
  public func unlink(id: UUID) async throws {
    try await store.remove(id)
    await retire(id)
  }

  /// Waits for previous desktops still being retired.
  func settled() async {
    for task in retiring.values { await task.value }
  }

  /// Stop new reads of `id`, wait for the ones under way, then remove its
  /// directory, so no native worker is left writing into a removed one.
  private func retire(_ id: UUID) async {
    forgotten.insert(id)
    if reads[id, default: 0] > 0 {
      await withCheckedContinuation { drained[id, default: []].append($0) }
    }
    guard !unclean.contains(id) else { return }
    await locations.discard(id: id)
  }

  private func endRead(_ id: UUID) {
    let left = reads[id, default: 1] - 1
    guard left == 0 else {
      reads[id] = left
      return
    }
    reads[id] = nil
    for waiter in drained.removeValue(forKey: id) ?? [] { waiter.resume() }
  }

  /// Open the product session to `desktop` through `products`. It counts as
  /// a read until it closes, so forgetting the desktop waits for it before
  /// that desktop's directory is removed.
  func openProduct(
    _ desktop: LinkedDesktop, instance: String, through products: any LinkedProductOpening
  ) async throws -> any GatewayProductExchange {
    guard !forgotten.contains(desktop.id) else { throw DesktopLinkFailure.other("forgotten") }
    reads[desktop.id, default: 0] += 1
    // The kept record is the one place the tunnel, relay, and address are
    // learned into: a caller's copy can be older than the last update.
    let kept = (try? await store.load())?.first { $0.id == desktop.id }
    let dialed =
      kept.map {
        desktop.updating(address: $0.address, relay: nil).reaching(
          tunnel: $0.tunnel, relay: $0.relay)
      } ?? desktop
    let exchange: any GatewayProductExchange
    do {
      exchange = try await products.open(dialed, instance: instance)
    } catch {
      endRead(desktop.id)
      throw error
    }
    return HeldProductExchange(
      exchange,
      learnIdentity: { [weak self] ready in await self?.learnIdentity(desktop.id, from: ready) },
      ready: { [weak self] exchange in await self?.learnReach(desktop.id, from: exchange) },
      closed: { [weak self] released in
        await self?.productClosed(desktop.id, released: released)
      })
  }

  /// Learn the gateway's stable identity (`ConnectionReady.gatewayId`) from
  /// the product session's ready payload and bind it onto the stored record.
  private func learnIdentity(_ id: UUID, from ready: Data) async {
    guard let dto = try? JSONDecoder().decode(GatewayReadyDTO.self, from: ready),
      !forgotten.contains(id)
    else { return }
    let gatewayID = dto.snapshot.identity.gatewayID
    guard !gatewayID.isEmpty else { return }
    try? await store.bind(gatewayID: gatewayID, for: id)
  }

  /// Ask the desktop where else it can be reached and keep the answer with its
  /// record, so the next dial away from its network can use it. No tunnel in
  /// the answer keeps the last one: the desktop says none while its tunnel is
  /// still starting, and a stale address only costs a dial that fails, since
  /// the pinned key decides which desktop answers. The relay is always the one
  /// the answer names, so a desktop that serves none is never dialed through
  /// one. A desktop that does not answer, one forgotten or paired over since,
  /// or an answer that failed changes nothing.
  private func learnReach(_ id: UUID, from exchange: any GatewayProductExchange) async {
    guard let answer = try? await exchange.request(method: "gateway.getReach", parameters: Data("{}".utf8)),
      let reach = Self.reach(answering: answer), !forgotten.contains(id)
    else { return }
    try? await store.remember(reach, for: id)
  }

  /// What a `gateway.getReach` answer that succeeded says: its tunnel when it is
  /// an `https` origin worth keeping, and the relay it names. Nil for an
  /// answer that failed or cannot be read.
  static func reach(answering answer: Data) -> DesktopReach? {
    guard let frame = try? JSONDecoder().decode(ReachFrame.self, from: answer), frame.ok
    else { return nil }
    let tunnel = frame.payload?.tunnel.flatMap { LinkedDesktop.isTunnelOrigin($0) ? $0 : nil }
    let relay = frame.payload?.relay.flatMap { $0.isEmpty ? nil : $0 }
    return DesktopReach(tunnel: tunnel, relay: relay)
  }

  private func productClosed(_ id: UUID, released: Bool) {
    if !released { unclean.insert(id) }
    endRead(id)
  }

  /// The chats `desktop` shares with this phone, read fresh from it.
  public func chats(of desktop: LinkedDesktop) async throws -> [NessaConversation] {
    try await reading(desktop) { session in
      let refresh = try await session.refresh()
      if let failure = refresh.read?.failure { throw Self.readFailure(failure) }
      var conversations: [NessaConversation] = []
      var after: RetainedEntryKey?
      var seen: Set<String> = []
      for _ in 0..<200 {
        guard let page = try await session.cataloguePage(after: after, maximum: 50) else {
          break
        }
        guard page.scope.receiver.utf8.elementsEqual(desktop.receiver.utf8) else {
          throw DesktopLinkFailure.other("receiver changed")
        }
        for entry in page.entries where !entry.deleted && entry.archived != true {
          guard seen.insert(entry.key.id).inserted else { continue }
          conversations.append(
            NessaConversation(
              conversationId: entry.key.id, title: entry.title, preview: entry.preview,
              updatedAtMs: Double(entry.updatedAtMs ?? entry.createdAtMs ?? entry.key.creation),
              running: false))
        }
        guard let next = page.next, next != after else { break }
        after = next
      }
      return conversations.sorted { $0.updatedAtMs > $1.updatedAtMs }
    }
  }

  /// One chat as this phone last read it from `desktop`.
  public func transcript(_ conversation: String, of desktop: LinkedDesktop) async throws
    -> NessaConversationView
  {
    try await reading(desktop) { session in
      let revision = UUID()
      let transcript = try await session.transcript(
        conversation: conversation, revision: revision)
      guard transcript.state == .retained, case .available(let projection) = transcript.view,
        projection.display.conversationId.utf8.elementsEqual(conversation.utf8)
      else { throw DesktopLinkFailure.other("transcript unavailable") }
      return projection.display
    }
  }

  private func reading<Value: Sendable>(
    _ desktop: LinkedDesktop,
    _ body: (any RetainedSession) async throws -> Value
  ) async throws -> Value {
    guard !forgotten.contains(desktop.id) else { throw DesktopLinkFailure.other("forgotten") }
    reads[desktop.id, default: 0] += 1
    defer { endRead(desktop.id) }
    let session: any RetainedSession
    do {
      let kept = (try? await store.load())?.first { $0.id == desktop.id }
      let address = kept?.address ?? desktop.address
      let relay = kept != nil ? kept?.relay : desktop.relay
      let location = try await locations.prepare(id: desktop.id, address: address)
      session = try await sessions.open(location.relaying(relay))
    } catch {
      throw Self.failure(error)
    }
    let result: Result<Value, Error>
    do {
      result = .success(try await body(session))
    } catch {
      result = .failure(error)
    }
    if (try? await session.close()) == nil { unclean.insert(desktop.id) }
    switch result {
    case .success(let value): return value
    case .failure(let error): throw Self.failure(error)
    }
  }

  // MARK: What the native answers mean here

  /// The enrollment ended, or its attempt failed, in a way waiting will not mend.
  static func ended(_ receipt: RetainedEnrollmentReceipt) -> DesktopLinkFailure? {
    if receipt.phase == .terminal {
      switch receipt.terminalCause {
      case .denied: return .denied
      case .cancelled: return .cancelled
      case .expired: return .expired
      case .credentialRevoked, .restarted, .none: return .other("terminal")
      }
    }
    if receipt.phase == .unclaimed || receipt.attemptState == .failed
      || receipt.attemptState == .superseded
    {
      switch receipt.attemptFailure {
      case .invalidProof: return .wrongCode
      case .connectionClosed, .handshakeDeadline, .verifierUnavailable: return .unreachable
      case .none: return .other("attempt ended")
      }
    }
    return nil
  }

  static func enrollmentFailure(_ failure: RetainedEnrollmentFailure) -> DesktopLinkFailure {
    switch failure.kind {
    case .crypto:
      return failure.crypto == .invalidCode || failure.crypto == .invalidProof
        ? .wrongCode : .other("crypto")
    case .wire:
      // An answer this version cannot read comes from another version of Nessa,
      // never from a code.
      guard failure.wire?.kind == .correlation else { return .versionsDiffer }
      switch failure.wire?.correlation {
      case .invalid: return .versionsDiffer
      case .expired: return .expired
      case .attemptsExhausted, .wrongActor, .staleGeneration: return .wrongCode
      default: return .other("wire")
      }
    case .refused: return .wrongCode
    case .introductionRefused: return .introductionRefused(failure.introduction ?? .unavailable)
    case .away: return .away
    case .io, .handshake: return .unreachable
    case .storage: return .storage
    default: return .other(failure.kind.rawValue)
    }
  }

  static func readFailure(_ failure: RetainedReadFailure) -> DesktopLinkFailure {
    switch failure {
    case .unreachable: return .unreachable
    case .away: return .away
    case .refused: return .denied
    case .quota, .cache, .cacheDamaged, .cacheUncertain: return .storage
    default: return .other(failure.rawValue)
    }
  }

  static func cloudFailure(_ failure: NessaCloudFailure) -> DesktopLinkFailure {
    switch failure {
    case .signedOut, .endedElsewhere: return .signedOut
    case .clockOff: return .clockOff
    case .unreachable: return .cloudUnavailable
    case .storage: return .storage
    case .notFinished, .tooLate, .refused, .other: return .other("cloud")
    }
  }

  static func failure(_ error: Error) -> DesktopLinkFailure {
    if let failure = error as? DesktopLinkFailure { return failure }
    if let failure = error as? NessaCloudFailure { return cloudFailure(failure) }
    if case .cloud(let failure) = error as? RetainedSessionError { return cloudFailure(failure) }
    if let error = error as? RetainedSessionError, case .session(let session) = error {
      if let enrollment = session.enrollment { return enrollmentFailure(enrollment) }
      if let cache = session.cache { return readFailure(cache) }
      if session.kind == .privateState || session.kind == .cache { return .storage }
      return .other(session.kind.rawValue)
    }
    if error is CancellationError { return .other("cancelled") }
    return .other(String(describing: error))
  }
}

/// `gateway.getReach`'s answer frame: where else the desktop can be reached.
private struct ReachFrame: Decodable {
  struct Reach: Decodable {
    let tunnel: String?
    let relay: String?
  }
  let ok: Bool
  let payload: Reach?
}

/// A product exchange that tells its desktop when it was first ready and when
/// it first closed, and whether its native session let go then.
private final class HeldProductExchange: GatewayProductExchange, @unchecked Sendable {
  private let inner: any GatewayProductExchange
  private let learnIdentity: @Sendable (Data) async -> Void
  private let readied: @Sendable (any GatewayProductExchange) async -> Void
  private let closed: @Sendable (Bool) async -> Void
  private let lock = NSLock()
  private var announced = false
  private var reported = false
  init(
    _ inner: any GatewayProductExchange,
    learnIdentity: @escaping @Sendable (Data) async -> Void,
    ready: @escaping @Sendable (any GatewayProductExchange) async -> Void,
    closed: @escaping @Sendable (Bool) async -> Void
  ) {
    self.inner = inner
    self.learnIdentity = learnIdentity
    self.readied = ready
    self.closed = closed
  }
  func ready() async throws -> Data {
    let ready = try await inner.ready()
    let first = lock.withLock {
      defer { announced = true }
      return !announced
    }
    // Bind identity before returning so callers see the learned gatewayID right away;
    // reach discovery stays off the caller's path.
    if first {
      await learnIdentity(ready)
      Task { [inner, readied] in await readied(inner) }
    }
    return ready
  }
  func request(method: String, parameters: Data) async throws -> Data {
    try await inner.request(method: method, parameters: parameters)
  }
  func events() async throws -> [Data] { try await inner.events() }
  func requestClose() { inner.requestClose() }
  func close() async -> GatewayProductCloseObservation {
    let observation = await inner.close()
    let first = lock.withLock {
      defer { reported = true }
      return !reported
    }
    if first { await closed(observation.released) }
    return observation
  }
}
