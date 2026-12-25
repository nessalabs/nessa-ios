import Foundation
import Testing

@testable import NessaFeatures

private let mac = FoundGateway(name: "Studio", gateway: "gw-1", address: "192.168.1.20:47650")

private func receipt(
  _ phase: RetainedEnrollmentPhase, receiver: String? = nil, expiry: UInt64 = 10_000,
  attempt: RetainedAttemptState? = nil, failure: RetainedAttemptFailure? = nil,
  cause: RetainedTerminalCause? = nil
) -> RetainedEnrollmentReceipt {
  RetainedEnrollmentReceipt(
    accessEpoch: nil, attemptFailure: failure, attemptState: attempt, audience: "gw-1",
    credential: nil, organization: nil, phase: phase,
    publicIntent: RetainedPublicIntent(
      attempt: Data([1]), consent: Data([2]), consentClass: .deviceRead,
      consentClassName: "device_read", expiryMs: expiry, generation: 1, invitation: Data([3])),
    receiver: receiver, resource: nil, terminalCause: cause)
}

private func statusOf(_ receipt: RetainedEnrollmentReceipt) -> RetainedStatus {
  RetainedStatus(
    completionCaptured: false, failure: nil, purge: nil, purgeAttempted: false,
    purgeFailure: nil, receipt: receipt)
}

/// A native session that answers enroll, then each status in turn.
private actor Native: RetainedSession {
  var enrolled: [String] = []
  var statuses: [RetainedStatus]
  let first: RetainedEnrollmentReceipt
  var pages: [RetainedCataloguePage?] = []
  var transcriptView: RetainedTranscript?
  var closes = 0
  var closeFails = false
  /// While set, a catalogue read waits until `release()`.
  var holding = false
  var held: CheckedContinuation<Void, Never>?
  init(first: RetainedEnrollmentReceipt, then statuses: [RetainedStatus] = []) {
    self.first = first
    self.statuses = statuses
  }
  func setPages(_ pages: [RetainedCataloguePage?]) { self.pages = pages }
  func setTranscript(_ value: RetainedTranscript) { transcriptView = value }
  func failClose() { closeFails = true }
  func hold() { holding = true }
  func release() {
    holding = false
    held?.resume()
    held = nil
  }
  func localEnrollment() -> RetainedLocalEnrollment? { nil }
  func enroll(code: String) -> RetainedEnrollmentReceipt {
    enrolled.append(code)
    return first
  }
  func retry(code: String) throws -> RetainedRetry { throw RetainedSessionError.invalidArgument }
  func status() throws -> RetainedStatus {
    guard !statuses.isEmpty else { throw RetainedSessionError.closed }
    return statuses.removeFirst()
  }
  func refresh() -> RetainedRefresh {
    RetainedRefresh(
      initial: statusOf(receipt(.active, receiver: "r1")), read: nil, recheck: nil,
      selectionFailure: nil)
  }
  func cataloguePage(after: RetainedEntryKey?, maximum: UInt32) async -> RetainedCataloguePage? {
    if holding { await withCheckedContinuation { held = $0 } }
    return pages.isEmpty ? nil : pages.removeFirst()
  }
  func transcript(conversation: String, revision: UUID) throws -> RetainedTranscript {
    guard let transcriptView else { throw RetainedSessionError.invalidArgument }
    return transcriptView
  }
  func purgeReceipt(receiver: String) -> RetainedPurge? { nil }
  func close() throws {
    closes += 1
    if closeFails { throw RetainedSessionError.closed }
  }
}

private struct Factory: RetainedSessionFactory {
  let session: Native
  func open(_ location: RetainedSessionLocation) -> any RetainedSession { session }
}

private struct Finder: GatewayFinding {
  let found: [FoundGateway]
  func find(within seconds: Double) -> [FoundGateway] { found }
}

private actor Store: LinkedDesktopStoring {
  var desktops: [LinkedDesktop] = []
  func load() -> [LinkedDesktop] { desktops }
  func save(_ desktop: LinkedDesktop) {
    if let index = desktops.firstIndex(where: { $0.id == desktop.id }) {
      desktops[index] = desktop
    } else {
      desktops.append(desktop)
    }
  }
  func remove(_ id: UUID) { desktops.removeAll { $0.id == id } }
  func remember(_ reach: DesktopReach, for id: UUID) {
    if let index = desktops.firstIndex(where: { $0.id == id }) {
      desktops[index] = desktops[index].learning(reach)
    }
  }
  func bind(gatewayID: String, for id: UUID) {
    if let index = desktops.firstIndex(where: { $0.id == id }), !gatewayID.isEmpty {
      desktops[index] = desktops[index].binding(gatewayID: gatewayID)
    }
  }
  func update(address: String?, relay: String?, for id: UUID) {
    if let index = desktops.firstIndex(where: { $0.id == id }) {
      desktops[index] = desktops[index].updating(address: address, relay: relay)
    }
  }
}

private struct BrokenStore: LinkedDesktopStoring {
  func load() throws -> [LinkedDesktop] { [] }
  func save(_ desktop: LinkedDesktop) throws { throw DesktopLinkFailure.storage }
  func remove(_ id: UUID) {}
  func remember(_ reach: DesktopReach, for id: UUID) throws { throw DesktopLinkFailure.storage }
  func bind(gatewayID: String, for id: UUID) throws { throw DesktopLinkFailure.storage }
  func update(address: String?, relay: String?, for id: UUID) throws {
    throw DesktopLinkFailure.storage
  }
}

private actor Locations: LinkedDesktopLocating {
  var prepared: [String] = []
  var discarded: [UUID] = []
  func prepare(id: UUID, address: String) -> RetainedSessionLocation {
    prepared.append(address)
    return RetainedSessionLocation(root: "/root", directory: "d", address: address)
  }
  func discard(id: UUID) { discarded.append(id) }
}

private actor Heard {
  var phases: [DesktopLinkPhase] = []
  func add(_ phase: DesktopLinkPhase) { phases.append(phase) }
}

private func linking(
  _ native: Native, store: any LinkedDesktopStoring = Store(), locations: Locations = Locations(),
  approvalSeconds: Double = 900
) -> DesktopLinking {
  DesktopLinking(
    finder: Finder(found: [mac]), store: store, locations: locations,
    sessions: Factory(session: native), pause: { _ in }, now: { 1_000 }, elapsed: { 1_000 },
    approvalSeconds: approvalSeconds)
}

@Test func pairingWaitsForApprovalThenKeepsTheDesktop() async throws {
  let native = Native(
    first: receipt(.claimed),
    then: [
      statusOf(receipt(.claimed)), statusOf(receipt(.approved)),
      statusOf(receipt(.active, receiver: "r1")),
    ])
  let store = Store()
  let locations = Locations()
  let heard = Heard()
  let desktop = try await linking(native, store: store, locations: locations)
    .link(code: "abcd2345", with: mac) { await heard.add($0) }
  #expect(await native.enrolled == ["ABCD-2345"])
  #expect(desktop.receiver == "r1")
  #expect(desktop.address == mac.address && desktop.name == "Studio")
  #expect(await store.desktops == [desktop])
  #expect(await heard.phases == [.approving(mac)])
  #expect(await locations.prepared == [mac.address])
  #expect(await locations.discarded.isEmpty)
  #expect(await native.closes == 1)
}

@Test func aDeniedPhoneIsToldAndKeepsNothing() async throws {
  let native = Native(
    first: receipt(.claimed), then: [statusOf(receipt(.terminal, cause: .denied))])
  let store = Store()
  let locations = Locations()
  await #expect(throws: DesktopLinkFailure.denied) {
    try await linking(native, store: store, locations: locations).link(code: "ABCD-2345", with: mac)
  }
  #expect(await store.desktops.isEmpty)
  #expect(await locations.discarded.count == 1)
  #expect(await native.closes == 1)
}

@Test func aWrongCodeIsSaidAsOne() async throws {
  let wrong = Native(first: receipt(.unclaimed, attempt: .failed, failure: .invalidProof))
  await #expect(throws: DesktopLinkFailure.wrongCode) {
    try await linking(wrong).link(code: "ABCD-2345", with: mac)
  }
  // Not a code at all: nothing is opened.
  let untouched = Native(first: receipt(.claimed))
  await #expect(throws: DesktopLinkFailure.wrongCode) {
    try await linking(untouched).link(code: "ABCD-234O", with: mac)
  }
  #expect(await untouched.enrolled.isEmpty)
}

@Test func theDesktopSaysWhenTheCodeExpired() async throws {
  let native = Native(
    first: receipt(.claimed), then: [statusOf(receipt(.terminal, cause: .expired))])
  await #expect(throws: DesktopLinkFailure.expired) {
    try await linking(native).link(code: "ABCD-2345", with: mac)
  }
}

@Test func aPhoneClockAheadOfTheDesktopDoesNotEndPairing() async throws {
  // The code's expiry (500) is already past by this phone's clock (1 000).
  let native = Native(
    first: receipt(.claimed, expiry: 500),
    then: [statusOf(receipt(.active, receiver: "r1", expiry: 500))])
  let desktop = try await linking(native).link(code: "ABCD-2345", with: mac)
  #expect(desktop.receiver == "r1")
}

@Test func waitingTooLongForTheOwnerStops() async throws {
  let native = Native(first: receipt(.approved))
  let locations = Locations()
  await #expect(throws: DesktopLinkFailure.expired) {
    try await linking(native, locations: locations, approvalSeconds: 0)
      .link(code: "ABCD-2345", with: mac)
  }
  #expect(await native.closes == 1)
  #expect(await locations.discarded.count == 1)
}

@Test func anUnavailableVerifierIsNotAWrongCode() async throws {
  let native = Native(first: receipt(.unclaimed, attempt: .failed, failure: .verifierUnavailable))
  await #expect(throws: DesktopLinkFailure.unreachable) {
    try await linking(native).link(code: "ABCD-2345", with: mac)
  }
}

@Test func pairingASecondMacKeepsTheFirstAndItsDirectory() async throws {
  let first = LinkedDesktop(
    id: UUID(), name: "First", gateway: "nk-first", address: mac.address, receiver: "r0",
    linkedAtMs: 1, nativeKey: "nk-first")
  let store = Store()
  await store.save(first)
  let locations = Locations()
  let native = Native(first: receipt(.active, receiver: "r1"))
  let linker = linking(native, store: store, locations: locations)
  let second = try await linker.link(code: "ABCD-2345", with: mac)
  #expect(await store.desktops == [first, second])
  await linker.settled()
  #expect(await locations.discarded.isEmpty)
}

@Test func reintroducingSameNativeKeyRetiresOnlyTheOlderRecord() async throws {
  let studioOld = LinkedDesktop(
    id: UUID(), name: "Studio", gateway: "nk-studio", address: "", receiver: "r0",
    linkedAtMs: 1, relay: "relay.nessa.dev:443", nativeKey: "nk-studio")
  let laptop = LinkedDesktop(
    id: UUID(), name: "Laptop", gateway: "nk-laptop", address: "", receiver: "r-lap",
    linkedAtMs: 2, relay: "relay.nessa.dev:443", nativeKey: "nk-laptop")
  let store = Store()
  await store.save(studioOld)
  await store.save(laptop)
  let locations = Locations()
  let native = Native(first: receipt(.active, receiver: "r1"))
  let linker = linking(native, store: store, locations: locations)
  let cloud = StubCloud(receipt: receipt(.active, receiver: "r1"))
  let cloudMac = CloudMac(
    id: "nk-studio", name: "Studio", relay: "relay.nessa.dev:443",
    seenAtMs: 3)
  let studioNew = try await linker.introduce(to: cloudMac, deviceName: "Phone", through: cloud)
  await linker.settled()
  #expect(await store.desktops == [laptop, studioNew])
  #expect(await locations.discarded == [studioOld.id])
}

@Test func aForgottenDesktopIsNotReadAgain() async throws {
  let desktop = LinkedDesktop(
    id: UUID(), name: "Studio", gateway: "gw-1", address: mac.address, receiver: "r1",
    linkedAtMs: 1)
  let store = Store()
  await store.save(desktop)
  let locations = Locations()
  let native = Native(first: receipt(.claimed))
  let linker = linking(native, store: store, locations: locations)
  try await linker.unlink(id: desktop.id)
  #expect(await store.desktops.isEmpty)
  #expect(await locations.discarded == [desktop.id])
  await #expect(throws: DesktopLinkFailure.other("forgotten")) {
    try await linker.chats(of: desktop)
  }
  #expect(await locations.prepared.isEmpty)
}

@Test func unlinkByIDDrainsOnlyThatDesktopAndKeepsOthers() async throws {
  let first = LinkedDesktop(
    id: UUID(), name: "Studio", gateway: "gw-1", address: mac.address, receiver: "r1",
    linkedAtMs: 1)
  let second = LinkedDesktop(
    id: UUID(), name: "Laptop", gateway: "gw-2", address: mac.address, receiver: "r2",
    linkedAtMs: 2)
  let store = Store()
  await store.save(first)
  await store.save(second)
  let locations = Locations()
  let native = Native(first: receipt(.claimed))
  await native.hold()
  let linker = linking(native, store: store, locations: locations)
  // A read on `second` is in flight; unlinking `first` must not block on `second`
  // or discard `second`'s directory.
  let readingSecond = Task { try await linker.chats(of: second) }
  while await native.held == nil { await Task.yield() }
  try await linker.unlink(id: first.id)
  #expect(await store.desktops == [second])
  #expect(await locations.discarded == [first.id])
  await native.release()
  _ = try? await readingSecond.value
  #expect(await locations.discarded == [first.id])
}

@Test func forgettingWaitsForAReadUnderWay() async throws {
  let desktop = LinkedDesktop(
    id: UUID(), name: "Studio", gateway: "gw-1", address: mac.address, receiver: "r1",
    linkedAtMs: 1)
  let store = Store()
  await store.save(desktop)
  let locations = Locations()
  let native = Native(first: receipt(.claimed))
  await native.hold()
  let linker = linking(native, store: store, locations: locations)
  let reading = Task { try await linker.chats(of: desktop) }
  while await native.held == nil { await Task.yield() }
  let forgetting = Task { try await linker.unlink(id: desktop.id) }
  while !(await store.desktops.isEmpty) { await Task.yield() }
  for _ in 0..<100 { await Task.yield() }
  #expect(await locations.discarded.isEmpty)
  await native.release()
  try await forgetting.value
  _ = try? await reading.value
  #expect(await locations.discarded == [desktop.id])
}

@Test func aReadThatWontCloseKeepsItsDirectory() async throws {
  let desktop = LinkedDesktop(
    id: UUID(), name: "Studio", gateway: "gw-1", address: mac.address, receiver: "r1",
    linkedAtMs: 1)
  let store = Store()
  await store.save(desktop)
  let locations = Locations()
  let native = Native(first: receipt(.claimed))
  await native.failClose()
  let linker = linking(native, store: store, locations: locations)
  _ = try await linker.chats(of: desktop)
  try await linker.unlink(id: desktop.id)
  #expect(await store.desktops.isEmpty)
  #expect(await locations.discarded.isEmpty)
}

@Test func aPairingThatWontCloseKeepsItsDirectory() async throws {
  let native = Native(first: receipt(.active, receiver: "r1"))
  await native.failClose()
  let store = Store()
  let locations = Locations()
  let linker = linking(native, store: store, locations: locations)
  let desktop = try await linker.link(code: "ABCD-2345", with: mac)
  #expect(await store.desktops == [desktop])
  try await linker.unlink(id: desktop.id)
  #expect(await locations.discarded.isEmpty)
}

@Test func anAbandonedPairingThatWontCloseKeepsItsDirectory() async throws {
  let native = Native(first: receipt(.approved))
  await native.failClose()
  let locations = Locations()
  await #expect(throws: DesktopLinkFailure.expired) {
    try await linking(native, locations: locations, approvalSeconds: 0)
      .link(code: "ABCD-2345", with: mac)
  }
  #expect(await native.closes == 1)
  #expect(await locations.discarded.isEmpty)
}

@Test func reintroducingSameMacDoesNotWaitForAReadOfItsPreviousRecord() async throws {
  let old = LinkedDesktop(
    id: UUID(), name: "Old", gateway: "nk-same", address: mac.address, receiver: "r1",
    linkedAtMs: 1, nativeKey: "nk-same")
  let store = Store()
  await store.save(old)
  let locations = Locations()
  // Pairing never reads the catalogue, so only the old desktop's read is held.
  let native = Native(first: receipt(.active, receiver: "r1"))
  await native.hold()
  let linker = linking(native, store: store, locations: locations)
  let reading = Task { try await linker.chats(of: old) }
  while await native.held == nil { await Task.yield() }
  let cloud = StubCloud(receipt: receipt(.active, receiver: "r1"))
  let cloudMac = CloudMac(
    id: "nk-same", name: "Studio", relay: "relay.nessa.dev:443",
    seenAtMs: 2)
  let desktop = try await linker.introduce(to: cloudMac, deviceName: "Phone", through: cloud)
  #expect(await store.desktops == [desktop])
  #expect(await locations.discarded.isEmpty)
  await native.release()
  _ = try? await reading.value
  await linker.settled()
  #expect(await locations.discarded == [old.id])
}

private struct StubCloud: NessaCloudAccountPort {
  let receipt: RetainedEnrollmentReceipt
  func current() async throws -> CloudSignIn { .signedOut }
  func signIn(deviceName: String) async throws { throw NessaCloudFailure.signedOut }
  func signOut() async throws {}
  func person() async throws -> CloudAccount { throw NessaCloudFailure.signedOut }
  func devices() async throws -> CloudDeviceList { throw NessaCloudFailure.signedOut }
  func remove(_ device: CloudDevice) async throws {}
  func introduce(_ mac: CloudMac, deviceName: String, on session: any RetainedSession)
    async throws -> CloudIntroduction
  {
    CloudIntroduction(receipt: receipt, fingerprint: "ABCD 1234")
  }
}

@Test func aPairingThatCannotBeSavedOrClosedKeepsItsDirectory() async throws {
  let native = Native(first: receipt(.active, receiver: "r1"))
  await native.failClose()
  let locations = Locations()
  await #expect(throws: DesktopLinkFailure.storage) {
    try await linking(native, store: BrokenStore(), locations: locations)
      .link(code: "ABCD-2345", with: mac)
  }
  #expect(await native.closes == 1)
  #expect(await locations.discarded.isEmpty)
}

@Test func theFileStoreForgetsOnlyTheDesktopItWasAskedTo() async throws {
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: root) }
  let store = LinkedDesktopsFileStore(root: root)
  let paired = LinkedDesktop(
    id: UUID(), name: "New", gateway: "gw-2", address: mac.address, receiver: "r2",
    linkedAtMs: 2)
  try await store.save(paired)
  try await store.remove(UUID())
  #expect(try await store.load() == [paired])
  try await store.remove(paired.id)
  #expect(try await store.load().isEmpty)
}

@Test func sharedChatsAreReadNewestFirstWithoutDeletedOrArchived() async throws {
  let native = Native(first: receipt(.claimed))
  let scope = RetainedScope(
    accessEpoch: "1", incarnation: "i", origin: "o", receiver: "r1", schema: "s", stream: "t")
  func entry(_ id: String, at: UInt64, deleted: Bool = false, archived: Bool = false)
    -> RetainedCatalogueEntry
  {
    RetainedCatalogueEntry(
      agent: nil, archived: archived, createdAtMs: at, deleted: deleted,
      key: RetainedEntryKey(creation: at, id: id), model: nil, preview: "p", revision: 1,
      title: id, updatedAtMs: at)
  }
  let next = RetainedEntryKey(creation: 3, id: "c")
  await native.setPages([
    RetainedCataloguePage(
      activeBoundary: nil, activeCursor: nil, completed: 1,
      entries: [entry("a", at: 1), entry("gone", at: 9, deleted: true)], generation: 1,
      next: next, scope: scope),
    RetainedCataloguePage(
      activeBoundary: nil, activeCursor: nil, completed: 2,
      entries: [entry("c", at: 3), entry("old", at: 8, archived: true)], generation: 1,
      next: nil, scope: scope),
  ])
  let desktop = LinkedDesktop(
    id: UUID(), name: "Studio", gateway: "gw-1", address: mac.address, receiver: "r1",
    linkedAtMs: 1)
  let chats = try await linking(native).chats(of: desktop)
  #expect(chats.map(\.id) == ["c", "a"])
}

@MainActor @Test func theViewModelPicksTheOnlyMacAndSaysFailuresPlainly() async throws {
  #expect(DesktopLinkViewModel.sentence(.noDesktop).contains("Native linking"))
  #expect(DesktopLinkViewModel.sentence(.away).contains("asleep"))
  #expect(DesktopLinkViewModel.sentence(.unreachable) != DesktopLinkViewModel.sentence(.away))
  #expect(!DesktopLinkViewModel.sentence(.other("wire")).contains("wire"))
  #expect(DesktopLinking.readFailure(.away) == .away)
  #expect(DesktopLinking.readFailure(.unreachable) == .unreachable)
}

/// A product exchange that only records how it was closed.
private final class Exchange: GatewayProductExchange, @unchecked Sendable {
  let released: Bool
  private let lock = NSLock()
  private var closes = 0
  init(released: Bool = true) { self.released = released }
  var closed: Int { lock.withLock { closes } }
  func ready() async throws -> Data { Data() }
  func request(method: String, parameters: Data) async throws -> Data { Data() }
  func events() async throws -> [Data] { [] }
  func requestClose() {}
  func close() async -> GatewayProductCloseObservation {
    lock.withLock { closes += 1 }
    return .init(released: released, failure: nil)
  }
}

private struct Products: LinkedProductOpening {
  let exchange: Exchange
  func open(_ desktop: LinkedDesktop, instance: String) async throws
    -> any GatewayProductExchange
  { exchange }
}

/// The product session to the Mac holds its directory like a read: forgetting
/// the Mac waits until the session closed, and one that did not let go keeps
/// the directory. A forgotten Mac opens no new session.
@Test func forgettingWaitsForTheProductSession() async throws {
  for released in [true, false] {
    let desktop = LinkedDesktop(
      id: UUID(), name: "Studio", gateway: "gw-1", address: mac.address, receiver: "r1",
      linkedAtMs: 1)
    let store = Store()
    await store.save(desktop)
    let locations = Locations()
    let linker = linking(Native(first: receipt(.claimed)), store: store, locations: locations)
    let inner = Exchange(released: released)
    let product = try await linker.openProduct(
      desktop, instance: "phone", through: Products(exchange: inner))
    let forgetting = Task { try await linker.unlink(id: desktop.id) }
    while !(await store.desktops.isEmpty) { await Task.yield() }
    for _ in 0..<100 { await Task.yield() }
    #expect(await locations.discarded.isEmpty)
    _ = await product.close()
    _ = await product.close()
    try await forgetting.value
    #expect(inner.closed == 2)
    #expect(await locations.discarded == (released ? [desktop.id] : []))
    await #expect(throws: DesktopLinkFailure.other("forgotten")) {
      try await linker.openProduct(desktop, instance: "phone", through: Products(exchange: inner))
    }
  }
}

/// A product exchange whose desktop answers `gateway.getReach` with `tunnel` and `relay`.
private final class Reaching: GatewayProductExchange, @unchecked Sendable {
  let tunnel: String?
  let relay: String?
  private let lock = NSLock()
  private var asked: [String] = []
  init(tunnel: String?, relay: String? = nil) {
    self.tunnel = tunnel
    self.relay = relay
  }
  var methods: [String] { lock.withLock { asked } }
  func ready() async throws -> Data { Data("{}".utf8) }
  func request(method: String, parameters: Data) async throws -> Data {
    lock.withLock { asked.append(method) }
    var payload: [String: Any] = ["tunnel": tunnel ?? NSNull()]
    if let relay { payload["relay"] = relay }
    return try JSONSerialization.data(withJSONObject: ["id": "1", "ok": true, "payload": payload])
  }
  func events() async throws -> [Data] { [] }
  func requestClose() {}
  func close() async -> GatewayProductCloseObservation { .init(released: true, failure: nil) }
}

/// Opens `exchange` and records the tunnel each opening was asked to dial.
private actor Dialed {
  var tunnels: [String?] = []
  var relays: [String?] = []
  func add(_ desktop: LinkedDesktop) {
    tunnels.append(desktop.tunnel)
    relays.append(desktop.relay)
  }
}
private struct DialingProducts: LinkedProductOpening {
  let exchange: Reaching
  let dialed: Dialed
  func open(_ desktop: LinkedDesktop, instance: String) async throws
    -> any GatewayProductExchange
  {
    await dialed.add(desktop)
    return exchange
  }
}

/// Once a product session is ready the phone asks where else its Mac can be
/// reached and keeps the answer with the Mac, so the next opening dials it
/// even from a copy of the record made before.
@Test func aReadyProductSessionLearnsTheMacsTunnelForTheNextDial() async throws {
  let desktop = LinkedDesktop(
    id: UUID(), name: "Studio", gateway: "gw-1", address: mac.address, receiver: "r1",
    linkedAtMs: 1)
  let store = Store()
  await store.save(desktop)
  let linker = linking(Native(first: receipt(.claimed)), store: store)
  let dialed = Dialed()
  let origin = "https://gateway.example.com"
  let relay = "relay.nessalabs.ai:443"
  for _ in 0..<2 {
    let reaching = Reaching(tunnel: origin, relay: relay)
    let product = try await linker.openProduct(
      desktop, instance: "phone", through: DialingProducts(exchange: reaching, dialed: dialed))
    _ = try await product.ready()
    let deadline = ContinuousClock.now + .seconds(5)
    // The second pass starts with the tunnel kept: wait for its own ask too.
    while ContinuousClock.now < deadline {
      let kept = await store.desktops.first?.tunnel
      if !reaching.methods.isEmpty, kept == origin { break }
      try await Task.sleep(for: .milliseconds(1))
    }
    #expect(await store.desktops == [desktop.reaching(tunnel: origin, relay: relay)])
    #expect(reaching.methods == ["gateway.getReach"])
    _ = await product.close()
  }
  #expect(await dialed.tunnels == [nil, origin])
  #expect(await dialed.relays == [nil, relay])
}

/// Only an answer that succeeded counts. Its tunnel is kept only when it is
/// an `https` origin; its relay is whatever it names, and none when it names
/// none or an empty one.
@Test func aReachAnswerKeepsAnHttpsTunnelAndTheRelayItNames() throws {
  func answer(ok: Bool = true, _ tunnel: String?, relay: String? = nil) throws -> Data {
    var payload: [String: Any] = ["tunnel": tunnel.map { $0 as Any } ?? NSNull()]
    if let relay { payload["relay"] = relay }
    return try JSONSerialization.data(withJSONObject: ["id": "1", "ok": ok, "payload": payload])
  }
  let origin = "https://gateway.example.com"
  let relay = "relay.nessalabs.ai:443"
  #expect(
    DesktopLinking.reach(answering: try answer(origin, relay: relay))
      == DesktopReach(tunnel: origin, relay: relay))
  #expect(DesktopLinking.reach(answering: try answer(ok: false, origin, relay: relay)) == nil)
  for dropped in [nil, "http://gateway.example.com", "https://a.example/path", "https://"] {
    #expect(
      DesktopLinking.reach(answering: try answer(dropped, relay: relay))
        == DesktopReach(tunnel: nil, relay: relay))
  }
  #expect(
    DesktopLinking.reach(answering: try answer(origin, relay: ""))
      == DesktopReach(tunnel: origin, relay: nil))
  #expect(
    DesktopLinking.reach(answering: try answer(origin)) == DesktopReach(tunnel: origin, relay: nil))
  #expect(DesktopLinking.reach(answering: Data("not json".utf8)) == nil)
}

/// An answer with no tunnel keeps the last one, since the Mac names none while
/// its tunnel is starting; an answer with no relay forgets the relay, so a Mac
/// that serves none is never dialed through one.
@Test func learningAReachKeepsTheTunnelAndReplacesTheRelay() {
  let desktop = LinkedDesktop(
    id: UUID(), name: "Studio", gateway: "gw-1", address: mac.address, receiver: "r1",
    linkedAtMs: 1, tunnel: "https://gateway.example.com", relay: "relay.nessalabs.ai:443")
  #expect(
    desktop.learning(DesktopReach(tunnel: nil, relay: nil))
      == desktop.reaching(tunnel: "https://gateway.example.com", relay: nil))
  #expect(
    desktop.learning(DesktopReach(tunnel: "https://other.example", relay: "relay.example:443"))
      == desktop.reaching(tunnel: "https://other.example", relay: "relay.example:443"))
}

private actor Opened {
  var locations: [RetainedSessionLocation] = []
  func add(_ location: RetainedSessionLocation) { locations.append(location) }
}
private struct RecordingFactory: RetainedSessionFactory {
  let session: Native
  let opened: Opened
  func open(_ location: RetainedSessionLocation) async -> any RetainedSession {
    await opened.add(location)
    return session
  }
}

/// A read opens its native session with the relay kept for the Mac, even
/// from a copy of the record made before the relay was learned.
@Test func aReadDialsTheRelayTheMacLastNamed() async throws {
  let desktop = LinkedDesktop(
    id: UUID(), name: "Studio", gateway: "gw-1", address: mac.address, receiver: "r1",
    linkedAtMs: 1)
  let store = Store()
  await store.save(desktop)
  let opened = Opened()
  let linker = DesktopLinking(
    finder: Finder(found: [mac]), store: store, locations: Locations(),
    sessions: RecordingFactory(session: Native(first: receipt(.claimed)), opened: opened),
    pause: { _ in }, now: { 1_000 }, elapsed: { 1_000 }, approvalSeconds: 900)
  _ = try? await linker.chats(of: desktop)
  await store.remember(DesktopReach(tunnel: nil, relay: "relay.nessalabs.ai:443"), for: desktop.id)
  _ = try? await linker.chats(of: desktop)
  await store.remember(DesktopReach(tunnel: nil, relay: nil), for: desktop.id)
  _ = try? await linker.chats(of: desktop)
  #expect(await opened.locations.map(\.relay) == [nil, "relay.nessalabs.ai:443", nil])
}

/// Keeping a tunnel never brings back a Mac forgotten, or overwrites one
/// paired, while the answer was on its way.
@Test func aLateTunnelAnswerKeepsOnlyTheMacItWasFor() async throws {
  let desktop = LinkedDesktop(
    id: UUID(), name: "Studio", gateway: "gw-1", address: mac.address, receiver: "r1",
    linkedAtMs: 1)
  let other = LinkedDesktop(
    id: UUID(), name: "Laptop", gateway: "gw-2", address: mac.address, receiver: "r2",
    linkedAtMs: 2)
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: root) }
  let store = LinkedDesktopsFileStore(root: root)
  let reach = DesktopReach(tunnel: "https://gateway.example.com", relay: "relay.nessalabs.ai:443")
  try await store.remember(reach, for: desktop.id)
  #expect(try await store.load().isEmpty)
  try await store.save(other)
  try await store.remember(reach, for: desktop.id)
  #expect(try await store.load() == [other])
  try await store.remember(reach, for: other.id)
  #expect(
    try await store.load()
      == [other.reaching(tunnel: "https://gateway.example.com", relay: "relay.nessalabs.ai:443")])
  try await store.remember(DesktopReach(tunnel: nil, relay: nil), for: other.id)
  #expect(
    try await store.load() == [other.reaching(tunnel: "https://gateway.example.com", relay: nil)])
}


@Test func transientPollFailuresDuringApprovalRecoverCleanly() async throws {
  let ioFailure = RetainedStatus(
    completionCaptured: false,
    failure: RetainedEnrollmentFailure(
      crypto: nil, ioDiagnostic: "reset", kind: .io, storage: nil, wire: nil, worker: nil),
    purge: nil, purgeAttempted: false, purgeFailure: nil, receipt: nil)
  let native = Native(
    first: receipt(.claimed),
    then: [
      ioFailure,
      ioFailure,
      statusOf(receipt(.active, receiver: "r1")),
    ])
  let store = Store()
  let desktop = try await linking(native, store: store).link(code: "abcd2345", with: mac)
  #expect(desktop.receiver == "r1")
  #expect(await store.desktops == [desktop])
}

@Test func repeatedTransientPollFailuresDuringApprovalStopPairing() async {
  let ioFailure = RetainedStatus(
    completionCaptured: false,
    failure: RetainedEnrollmentFailure(
      crypto: nil, ioDiagnostic: "reset", kind: .io, storage: nil, wire: nil, worker: nil),
    purge: nil, purgeAttempted: false, purgeFailure: nil, receipt: nil)
  let native = Native(
    first: receipt(.claimed),
    then: [ioFailure, ioFailure, ioFailure, ioFailure])
  await #expect(throws: DesktopLinkFailure.unreachable) {
    _ = try await linking(native).link(code: "abcd2345", with: mac)
  }
}

@Test func oldLinkedDesktopJSONDecodesCompatibly() throws {
  let id = UUID()
  let oldJSON: [String: Any] = [
    "id": id.uuidString,
    "name": "Studio",
    "gateway": "gw-legacy",
    "address": "192.168.1.20:47650",
    "receiver": "r1",
    "linkedAtMs": 1_234,
    "tunnel": "https://studio.example.com",
    "relay": "relay.nessa.dev:443",
    "fingerprint": "ABCD 1234",
  ]
  let data = try JSONSerialization.data(withJSONObject: oldJSON)
  let decoded = try JSONDecoder().decode(LinkedDesktop.self, from: data)
  #expect(decoded.id == id)
  #expect(decoded.name == "Studio")
  #expect(decoded.gateway == "gw-legacy")
  #expect(decoded.address == "192.168.1.20:47650")
  #expect(decoded.receiver == "r1")
  #expect(decoded.linkedAtMs == 1_234)
  #expect(decoded.tunnel == "https://studio.example.com")
  #expect(decoded.relay == "relay.nessa.dev:443")
  #expect(decoded.fingerprint == "ABCD 1234")
  #expect(decoded.gatewayID == nil)
  #expect(decoded.nativeKey == nil)
  #expect(decoded.audience == nil)
}

@Test func learningAReachPreservesIdentityFields() {
  let desktop = LinkedDesktop(
    id: UUID(), name: "Studio", gateway: "nk-1", address: "", receiver: "r1",
    linkedAtMs: 1, relay: "relay.nessa.dev:443", gatewayID: "gw-stable-1",
    nativeKey: "nk-1", audience: "aud-1")
  let updated = desktop.learning(
    DesktopReach(tunnel: "https://studio.example.com", relay: "relay2.nessa.dev:443"))
  #expect(updated.gatewayID == "gw-stable-1")
  #expect(updated.nativeKey == "nk-1")
  #expect(updated.audience == "aud-1")
}

private final class StubProductExchange: GatewayProductExchange, @unchecked Sendable {
  let readyPayload: Data
  init(readyPayload: Data) { self.readyPayload = readyPayload }
  func ready() async throws -> Data { readyPayload }
  func request(method: String, parameters: Data) async throws -> Data {
    Data("{\"ok\":false}".utf8)
  }
  func events() async throws -> [Data] { [] }
  func requestClose() {}
  func close() async -> GatewayProductCloseObservation {
    GatewayProductCloseObservation(released: true, failure: nil)
  }
}

private struct StubProductOpener: LinkedProductOpening {
  let exchange: StubProductExchange
  func open(_ desktop: LinkedDesktop, instance: String) async throws -> any GatewayProductExchange {
    exchange
  }
}

private func productReadyJSON(gatewayID: String) throws -> Data {
  let payload: [String: Any] = [
    "version": 1,
    "gatewayId": gatewayID,
    "principalId": "owner",
    "organizationId": "org",
    "membershipId": "membership",
    "credentialId": "credential",
    "audienceId": "audience",
    "buildVersion": "0.0.0",
    "complete": true,
    "expiresAtSeconds": NSNull(),
    "methods": ["sessions.get"],
    "grants": [["action": "record.read", "resource": ["organizationId": "org", "id": gatewayID]]],
  ]
  return try JSONSerialization.data(withJSONObject: payload)
}

@Test func heldProductExchangeReadyBindsGatewayID() async throws {
  let desktop = LinkedDesktop(
    id: UUID(), name: "Studio", gateway: "nk-studio", address: "", receiver: "r1",
    linkedAtMs: 1, relay: "relay.nessa.dev:443", nativeKey: "nk-studio")
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: root) }
  let store = LinkedDesktopsFileStore(root: root)
  try await store.save(desktop)
  let linker = linking(Native(first: receipt(.claimed)), store: store)
  let exchange = try await linker.openProduct(
    desktop, instance: "phone",
    through: StubProductOpener(
      exchange: StubProductExchange(readyPayload: try productReadyJSON(gatewayID: "gw-studio-42"))))
  _ = try await exchange.ready()
  let reloaded = try await store.load().first { $0.id == desktop.id }
  #expect(reloaded?.gatewayID == "gw-studio-42")
  #expect(reloaded?.nativeKey == "nk-studio")
  _ = await exchange.close()
}

@Test func bindGatewayIDIgnoresForgottenOrReplacedDesktop() async throws {
  let first = LinkedDesktop(
    id: UUID(), name: "Studio", gateway: "nk-1", address: "", receiver: "r1", linkedAtMs: 1)
  let second = LinkedDesktop(
    id: UUID(), name: "Laptop", gateway: "nk-2", address: "", receiver: "r2", linkedAtMs: 2)
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: root) }
  let store = LinkedDesktopsFileStore(root: root)
  try await store.bind(gatewayID: "gw-1", for: first.id)
  #expect(try await store.load().isEmpty)
  try await store.save(second)
  try await store.bind(gatewayID: "gw-1", for: first.id)
  #expect(try await store.load() == [second])
  try await store.bind(gatewayID: "gw-2", for: second.id)
  #expect(try await store.load() == [second.binding(gatewayID: "gw-2")])
}

@Test func updateAddressAndRelayUpdatesOnlyThatDesktop() async throws {
  let first = LinkedDesktop(
    id: UUID(), name: "Studio", gateway: "nk-1", address: "192.168.1.10:47650", receiver: "r1",
    linkedAtMs: 1, relay: "relay1.nessa.dev:443")
  let second = LinkedDesktop(
    id: UUID(), name: "Laptop", gateway: "nk-2", address: "", receiver: "r2",
    linkedAtMs: 2, relay: "relay1.nessa.dev:443")
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: root) }
  let store = LinkedDesktopsFileStore(root: root)
  try await store.save(first)
  try await store.save(second)
  try await store.update(address: "192.168.1.99:47650", relay: nil, for: first.id)
  try await store.update(address: nil, relay: "relay2.nessa.dev:443", for: second.id)
  let loaded = try await store.load()
  #expect(loaded == [
    first.updating(address: "192.168.1.99:47650", relay: nil),
    second.updating(address: nil, relay: "relay2.nessa.dev:443"),
  ])
}
