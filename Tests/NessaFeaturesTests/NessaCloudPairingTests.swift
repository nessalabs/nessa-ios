import Foundation
import NessaNative
import Security
import Testing

@testable import NessaFeatures

private let studio = CloudMac(
  id: "ab01", name: "Studio", relay: "relay.nessa.dev:443", seenAtMs: 1_000)
private let laptop = CloudMac(
  id: "cd02", name: "Laptop", relay: "relay.nessa.dev:443", seenAtMs: 2_000)
private let thisPhone = CloudDevice(
  id: "s-phone", kind: .phone, name: "Ada's iPhone", isThisPhone: true, seenAtMs: 3_000)
private let browser = CloudDevice(id: "s-web", kind: .browser, name: "Safari", seenAtMs: 1_500)
private let ada = CloudAccount(id: "u1", name: "Ada", email: "ada@example.com")

private func listed(_ mac: CloudMac) -> CloudDevice {
  CloudDevice(
    id: "s-" + mac.id, kind: .computer, name: mac.name, seenAtMs: mac.seenAtMs,
    reach: CloudReach(nativeKey: mac.id, relay: mac.relay))
}

private func receipt(
  _ phase: RetainedEnrollmentPhase, receiver: String? = nil, cause: RetainedTerminalCause? = nil
) -> RetainedEnrollmentReceipt {
  RetainedEnrollmentReceipt(
    accessEpoch: nil, attemptFailure: nil, attemptState: nil, audience: "gw-1",
    credential: nil, organization: nil, phase: phase,
    publicIntent: RetainedPublicIntent(
      attempt: Data([1]), consent: Data([2]), consentClass: .deviceRead,
      consentClassName: "device_read", expiryMs: 10_000, generation: 1, invitation: Data([3])),
    receiver: receiver, resource: nil, terminalCause: cause)
}

private func statusOf(_ receipt: RetainedEnrollmentReceipt) -> RetainedStatus {
  RetainedStatus(
    completionCaptured: false, failure: nil, purge: nil, purgeAttempted: false,
    purgeFailure: nil, receipt: receipt)
}

private func refusal(
  _ kind: RetainedEnrollmentFailureKind, _ why: IntroductionRefusal? = nil,
  wire: RetainedWireFailure? = nil
) -> RetainedSessionError {
  RetainedSessionError.session(
    RetainedSessionFailure(
      cache: nil,
      enrollment: RetainedEnrollmentFailure(
        crypto: nil, ioDiagnostic: nil, kind: kind, storage: nil, wire: wire, worker: nil,
        introduction: why),
      kind: .enrollment, privateState: nil, runtimeDiagnostic: nil))
}

/// A native session whose status answers each of `statuses` in turn.
private actor Session: RetainedSession {
  var statuses: [RetainedStatus]
  var closes = 0
  init(statuses: [RetainedStatus]) { self.statuses = statuses }
  func localEnrollment() -> RetainedLocalEnrollment? { nil }
  func enroll(code: String) throws -> RetainedEnrollmentReceipt {
    throw RetainedSessionError.invalidArgument
  }
  func retry(code: String) throws -> RetainedRetry { throw RetainedSessionError.invalidArgument }
  func status() throws -> RetainedStatus {
    guard !statuses.isEmpty else { throw RetainedSessionError.closed }
    return statuses.removeFirst()
  }
  func refresh() throws -> RetainedRefresh { throw RetainedSessionError.invalidArgument }
  func cataloguePage(after: RetainedEntryKey?, maximum: UInt32) -> RetainedCataloguePage? { nil }
  func transcript(conversation: String, revision: UUID) throws -> RetainedTranscript {
    throw RetainedSessionError.invalidArgument
  }
  func purgeReceipt(receiver: String) -> RetainedPurge? { nil }
  func close() { closes += 1 }
}

private actor Factory: RetainedSessionFactory {
  let session: Session
  var opened: [RetainedSessionLocation] = []
  init(session: Session) { self.session = session }
  func open(_ location: RetainedSessionLocation) -> any RetainedSession {
    opened.append(location)
    return session
  }
}

private actor Store: LinkedDesktopStoring {
  var desktops: [LinkedDesktop]
  init(desktops: [LinkedDesktop] = []) { self.desktops = desktops }
  init(desktop: LinkedDesktop?) { self.desktops = desktop.map { [$0] } ?? [] }
  func load() -> [LinkedDesktop] { desktops }
  func save(_ desktop: LinkedDesktop) {
    if let index = desktops.firstIndex(where: { $0.id == desktop.id }) {
      desktops[index] = desktop
    } else {
      desktops.append(desktop)
    }
  }
  func remove(_ id: UUID) { desktops.removeAll { $0.id == id } }
  func remember(_ reach: DesktopReach, for id: UUID) {}
  func bind(gatewayID: String, for id: UUID) {
    if let index = desktops.firstIndex(where: { $0.id == id }) {
      desktops[index] = desktops[index].binding(gatewayID: gatewayID)
    }
  }
  func update(address: String?, relay: String?, for id: UUID) {
    if let index = desktops.firstIndex(where: { $0.id == id }) {
      desktops[index] = desktops[index].updating(address: address, relay: relay)
    }
  }
}

private struct Locations: LinkedDesktopLocating {
  func prepare(id: UUID, address: String) -> RetainedSessionLocation {
    RetainedSessionLocation(root: "/root", directory: "d", address: address)
  }
  func discard(id: UUID) {}
}

private struct NoFinder: GatewayFinding {
  func find(within seconds: Double) -> [FoundGateway] { [] }
}

/// A gate a test holds an answer behind.
private actor Gate {
  private var open = false
  private var waiters: [CheckedContinuation<Void, Never>] = []
  private(set) var waiting = 0
  func pass() async {
    guard !open else { return }
    waiting += 1
    await withCheckedContinuation { waiters.append($0) }
  }
  func release() {
    open = true
    waiters.forEach { $0.resume() }
    waiters = []
  }
}

/// The Nessa account, answering as each test sets it up.
private actor Cloud: NessaCloudAccountPort {
  var kept: CloudSignIn
  var who = ada
  var signInFailure: NessaCloudFailure?
  var signOutFailure: NessaCloudFailure?
  var removeFailure: NessaCloudFailure?
  var devicesResult: Result<[CloudDevice], NessaCloudFailure> = .success([])
  var introduceFailure: (any Error)?
  var journal: [String] = []
  /// Holds the next listing: it answers what was true when it was asked.
  var listingGate: Gate?
  init(kept: CloudAccount? = nil) {
    self.kept = kept.map { .signedIn(accountID: $0.id) } ?? .signedOut
  }
  func set(macs: Result<[CloudMac], NessaCloudFailure>) { devicesResult = macs.map { $0.map(listed) } }
  func set(devices: [CloudDevice]) { devicesResult = .success(devices) }
  func set(signIn failure: NessaCloudFailure?) { signInFailure = failure }
  func set(signOut failure: NessaCloudFailure?) { signOutFailure = failure }
  func set(remove failure: NessaCloudFailure?) { removeFailure = failure }
  func set(introduceFailure: any Error) { self.introduceFailure = introduceFailure }
  func set(who: CloudAccount) { self.who = who }
  func hold(listing gate: Gate) { listingGate = gate }
  /// Somebody removes this phone on another device: the next request learns it.
  func endElsewhere() {
    kept = .endedElsewhere
    devicesResult = .failure(.endedElsewhere)
  }
  func current() -> CloudSignIn { kept }
  func signIn(deviceName: String) throws {
    journal.append("sign in \(deviceName)")
    if let signInFailure { throw signInFailure }
    kept = .signedIn(accountID: who.id)
  }
  func signOut() throws {
    journal.append("sign out")
    if let signOutFailure { throw signOutFailure }
    kept = .signedOut
  }
  func person() throws -> CloudAccount {
    switch kept {
    case .signedIn: return who
    case .signedOut: throw NessaCloudFailure.signedOut
    case .endedElsewhere: throw NessaCloudFailure.endedElsewhere
    }
  }
  func devices() async throws -> CloudDeviceList {
    journal.append("devices")
    let answer = devicesResult
    let asked = kept
    if let gate = listingGate {
      listingGate = nil
      await gate.pass()
    }
    let devices = try answer.get()
    guard case .signedIn(let id) = asked else { throw NessaCloudFailure.signedOut }
    return CloudDeviceList(accountID: id, devices: devices)
  }
  func remove(_ device: CloudDevice) throws {
    journal.append("remove \(device.name)")
    if let removeFailure { throw removeFailure }
    devicesResult = devicesResult.map { $0.filter { $0.id != device.id } }
  }
  func introduce(_ mac: CloudMac, deviceName: String, on session: any RetainedSession)
    throws -> CloudIntroduction
  {
    journal.append("introduce \(mac.name) as \(deviceName)")
    if let introduceFailure { throw introduceFailure }
    return CloudIntroduction(receipt: receipt(.claimed), fingerprint: "F98D 04C0 7851 5FD8")
  }
}

private actor Heard {
  var phases: [DesktopLinkPhase] = []
  func add(_ phase: DesktopLinkPhase) { phases.append(phase) }
}

private func approving() -> Session {
  Session(statuses: [
    statusOf(receipt(.claimed)), statusOf(receipt(.approved)),
    statusOf(receipt(.active, receiver: "r1")),
  ])
}

private func linking(
  _ session: Session, store: Store = Store(),
  pause: @escaping @Sendable (Double) async throws -> Void = { _ in }
) -> (DesktopLinking, Factory) {
  let factory = Factory(session: session)
  let linking = DesktopLinking(
    finder: NoFinder(), store: store, locations: Locations(), sessions: factory,
    pause: pause, now: { 1_000 }, elapsed: { 1_000 })
  return (linking, factory)
}

/// Waits, a bounded number of turns, until `condition` holds.
@MainActor private func eventually(_ condition: @MainActor () -> Bool) async {
  for _ in 0..<2_000 {
    if condition() { return }
    try? await Task.sleep(nanoseconds: 1_000_000)
  }
}

// MARK: The introduction, through the existing approval wait

@Test func anIntroducedMacIsKeptOnceItsOwnerApproves() async throws {
  let store = Store()
  let (linking, factory) = linking(approving(), store: store)
  let heard = Heard()
  let desktop = try await linking.introduce(to: studio, deviceName: "Ada's iPhone", through: Cloud())
  { await heard.add($0) }
  #expect(desktop.receiver == "r1" && desktop.name == "Studio")
  // Known only through its relay: no address to dial, the relay to reach it by.
  #expect(desktop.address.isEmpty && desktop.relay == "relay.nessa.dev:443")
  #expect(await factory.opened.map(\.relay) == ["relay.nessa.dev:443"])
  // The fingerprint the owner compared stays with the Mac, for its page in Settings.
  #expect(desktop.fingerprint == "F98D 04C0 7851 5FD8")
  // Introduction records the Mac's native key separately from the legacy gateway field.
  #expect(desktop.nativeKey == studio.id)
  #expect(await store.desktops == [desktop])
  #expect(
    await heard.phases == [.confirming(studio.gateway, fingerprint: "F98D 04C0 7851 5FD8")])
}

@Test func aMacThatTurnsTheIntroductionAwaySaysWhy() async {
  for why in [IntroductionRefusal.notThisAccount, .busy, .recentlyDeclined, .unavailable] {
    let cloud = Cloud()
    await cloud.set(introduceFailure: refusal(.introductionRefused, why))
    let store = Store()
    let (linking, _) = linking(approving(), store: store)
    await #expect(throws: DesktopLinkFailure.introductionRefused(why)) {
      try await linking.introduce(to: studio, deviceName: "x", through: cloud)
    }
    #expect(await store.desktops.isEmpty)
  }
}

@MainActor @Test func aMacWithAnotherVersionSaysSoInsteadOfBlamingACode() async {
  for wire in [
    RetainedWireFailure(correlation: .invalid, kind: .correlation),
    RetainedWireFailure(correlation: nil, kind: .invalid),
    RetainedWireFailure(correlation: nil, kind: .tooLarge),
  ] {
    let cloud = Cloud()
    await cloud.set(introduceFailure: refusal(.wire, wire: wire))
    let store = Store()
    let (linking, _) = linking(approving(), store: store)
    await #expect(throws: DesktopLinkFailure.versionsDiffer) {
      try await linking.introduce(to: studio, deviceName: "x", through: cloud)
    }
    #expect(await store.desktops.isEmpty)
    #expect(!ConnectionRecovery.retryable(refusal(.wire, wire: wire)))
  }
  #expect(
    DesktopLinkViewModel.sentence(.versionsDiffer)
      == "This phone and your Mac have different versions of Nessa. Update both, then try again.")
}

@Test func anIntroductionRefusedWithoutAReasonNeverNamesACode() async {
  let cloud = Cloud()
  await cloud.set(introduceFailure: refusal(.refused))
  let (linking, _) = linking(approving())
  await #expect(throws: DesktopLinkFailure.introductionRefused(.unavailable)) {
    try await linking.introduce(to: studio, deviceName: "x", through: cloud)
  }
}

@MainActor @Test func aMacTheRelayCannotReachIsAsleep() {
  #expect(DesktopLinking.failure(refusal(.away)) == .away)
  #expect(DesktopLinkViewModel.sentence(.away) == "Your Mac is asleep or offline.")
}

@Test func theAccountsOwnFailuresAskForSignInOrRetry() {
  #expect(DesktopLinking.failure(RetainedSessionError.cloud(.signedOut)) == .signedOut)
  #expect(DesktopLinking.failure(NessaCloudFailure.signedOut) == .signedOut)
  #expect(DesktopLinking.failure(RetainedSessionError.cloud(.unreachable)) == .cloudUnavailable)
  #expect(!ConnectionRecovery.retryable(RetainedSessionError.cloud(.unreachable)))
}

@MainActor @Test func refusalsReadAsPlainSentences() {
  #expect(
    DesktopLinkViewModel.sentence(.introductionRefused(.notThisAccount))
      == "This Mac is signed in to a different Nessa account.")
  #expect(
    DesktopLinkViewModel.sentence(.introductionRefused(.busy))
      == "Your Mac is already reviewing a phone. Try again in a few minutes.")
  #expect(
    DesktopLinkViewModel.sentence(.introductionRefused(.recentlyDeclined))
      == "Your Mac declined this phone. Try again later.")
  for why in [IntroductionRefusal.unavailable, .invalid] {
    #expect(
      DesktopLinkViewModel.sentence(.introductionRefused(why))
        == "Your Mac couldn't take the request right now.")
  }
}

// MARK: The view model's state machine

@MainActor private func models(
  _ cloud: Cloud, session: Session = approving(), store: Store = Store(),
  pause: @escaping @Sendable (Double) async throws -> Void = { _ in }
) -> (NessaCloudViewModel, DesktopLinkViewModel) {
  let link = DesktopLinkViewModel(linking: linking(session, store: store, pause: pause).0)
  return (NessaCloudViewModel(cloud: cloud, link: link, deviceName: "Ada's iPhone"), link)
}

@MainActor @Test func signedOutStartsAtTheSignInButton() async {
  let (model, _) = models(Cloud())
  await model.load()
  model.start()
  #expect(model.phase == .signedOut && model.account == nil && model.available)
}

@MainActor @Test func closingTheSignInSheetGoesBackQuietly() async {
  let cloud = Cloud()
  await cloud.set(signIn: .notFinished)
  let (model, _) = models(cloud)
  model.signIn()
  #expect(model.phase == .signingIn)
  await eventually { model.phase != .signingIn }
  #expect(model.phase == .signedOut && model.account == nil)
}

@MainActor @Test func signingInWithNoMacsSaysSo() async {
  let cloud = Cloud()
  let (model, link) = models(cloud)
  model.signIn()
  await eventually { model.phase == .macs([]) }
  #expect(model.phase == .macs([]))
  #expect(link.phase == .idle)
  // The name and email arrive after the list.
  await eventually { model.account == ada }
  #expect(model.account == ada)
  #expect(await cloud.journal == ["sign in Ada's iPhone", "devices"])
}

@MainActor @Test func signingInFromSettingsDoesNotPair() async {
  let cloud = Cloud()
  await cloud.set(macs: .success([studio]))
  let (model, link) = models(cloud)
  model.signIn(findingMacs: false)
  await eventually { model.account == ada }
  #expect(model.phase == .signedOut && model.signedIn && link.phase == .idle)
  #expect(model.listedMacs == [studio])
  #expect(await cloud.journal == ["sign in Ada's iPhone", "devices"])
}

@MainActor @Test func oneMacConnectsOnItsOwnAndWaitsForApproval() async {
  let cloud = Cloud()
  await cloud.set(macs: .success([studio]))
  let store = Store()
  let (model, link) = models(cloud, store: store)
  model.signIn()
  await eventually { if case .linked = link.phase { true } else { false } }
  guard case .linked(let desktop) = link.phase else {
    Issue.record("not linked: \(link.phase)")
    return
  }
  #expect(desktop.name == "Studio" && link.current == desktop)
  #expect(await cloud.journal == ["sign in Ada's iPhone", "devices", "introduce Studio as Ada's iPhone"])
}

@MainActor @Test func theFingerprintShowsWhileTheMacDecides() async {
  let cloud = Cloud(kept: ada)
  await cloud.set(macs: .success([studio]))
  // The owner has not answered yet: the wait between status reads outlasts the test.
  let session = Session(statuses: [statusOf(receipt(.claimed))])
  let (model, link) = models(cloud, session: session) { _ in
    try await Task.sleep(nanoseconds: 60_000_000_000)
  }
  await model.load()
  model.start()
  await eventually { if case .confirming = link.phase { true } else { false } }
  #expect(link.phase == .confirming(studio.gateway, fingerprint: "F98D 04C0 7851 5FD8"))
  #expect(link.busy)
  link.reset()
  #expect(link.phase == .idle)
}

@MainActor @Test func severalMacsArePickedFrom() async {
  let cloud = Cloud(kept: ada)
  await cloud.set(macs: .success([laptop, studio]))
  let (model, link) = models(cloud)
  await model.load()
  model.start()
  await eventually { model.phase == .macs([laptop, studio]) }
  #expect(model.phase == .macs([laptop, studio]) && link.phase == .idle)
  model.connect(studio)
  #expect(link.phase == .introducing(studio.gateway))
  await eventually { if case .linked = link.phase { true } else { false } }
  #expect(link.current?.name == "Studio")
}

@MainActor @Test func aRefusedIntroductionIsToldAndTriedAgain() async {
  let cloud = Cloud(kept: ada)
  await cloud.set(macs: .success([laptop, studio]))
  await cloud.set(introduceFailure: refusal(.introductionRefused, .notThisAccount))
  let (model, link) = models(cloud)
  await model.load()
  model.start()
  await eventually { model.phase == .macs([laptop, studio]) }
  model.connect(studio)
  await eventually { if case .failed = link.phase { true } else { false } }
  #expect(link.phase == .failed(.introductionRefused(.notThisAccount)))
  model.recover(from: .introductionRefused(.notThisAccount))
  #expect(link.phase == .idle)
  await eventually { model.phase == .macs([laptop, studio]) }
  #expect(await cloud.journal.filter { $0 == "devices" }.count == 2)
}

@MainActor @Test func aPhoneRemovedElsewhereSaysSoAndAsksToSignInAgain() async {
  let cloud = Cloud(kept: ada)
  await cloud.set(macs: .success([laptop, studio]))
  let (model, _) = models(cloud)
  await model.load()
  await model.refresh()
  #expect(model.signedIn && !model.endedElsewhere && model.devices.count == 2)

  await cloud.endElsewhere()
  model.findMacs()
  await eventually { model.phase == .failed(.endedElsewhere) }
  #expect(model.phase == .failed(.endedElsewhere) && model.endedElsewhere)
  #expect(!model.signedIn && model.account == nil && model.devices.isEmpty)
  #expect(model.signsInAgain(after: .endedElsewhere))
  #expect(
    NessaCloudViewModel.sentence(NessaCloudFailure.endedElsewhere)
      == NessaCloudViewModel.endedElsewhereSentence)

  await cloud.set(macs: .success([]))
  model.recover(from: .signedOut)
  await eventually { model.phase == .macs([]) }
  #expect(model.signedIn && !model.endedElsewhere)
  #expect(await cloud.journal.contains("sign in Ada's iPhone"))
}

@MainActor @Test func settingsLearnsThatThePhoneWasRemovedElsewhere() async {
  let cloud = Cloud(kept: ada)
  let (model, _) = models(cloud)
  await model.load()
  await cloud.endElsewhere()
  await model.refresh()
  #expect(model.endedElsewhere && !model.signedIn && model.phase == .signedOut)
  // Closing the sign-in sheet leaves the reason standing.
  await cloud.set(signIn: .notFinished)
  model.signIn(findingMacs: false)
  await eventually { model.phase == .signedOut }
  #expect(model.endedElsewhere)
}

@MainActor @Test func aPhoneThatWasRemovedBeforeLaunchStartsAtTheReason() async {
  let cloud = Cloud()
  await cloud.endElsewhere()
  let (model, _) = models(cloud)
  model.start()
  await eventually { model.endedElsewhere }
  #expect(model.endedElsewhere && !model.signedIn && model.phase == .signedOut)
  #expect(await cloud.journal.isEmpty)
}

@MainActor @Test func signingOutKeepsThePairedMac() async {
  let desktop = LinkedDesktop(
    id: UUID(), name: "Studio", gateway: "ab01", address: "", receiver: "r1", linkedAtMs: 1)
  let store = Store(desktop: desktop)
  let cloud = Cloud(kept: ada)
  let (model, link) = models(cloud, store: store)
  await link.load()
  await model.load()
  // Whose account it is comes from Nessa Cloud; that there is one, from the phone.
  #expect(model.account == CloudAccount(id: "u1"))
  await model.refresh()
  #expect(model.account == ada)
  await model.signOut()
  #expect(model.account == nil && model.phase == .signedOut)
  let kept = await store.desktops
  #expect(link.current == desktop && kept == [desktop])
}

@MainActor @Test func aListedDeviceSaysOnlyWhenItWasLastSeen() {
  let now = Date(timeIntervalSince1970: 10_000_000)
  let nowMs = 10_000_000_000.0
  let hour = 3_600_000.0
  // Nessa Cloud keeps the hour, so less than two of them reads the same.
  #expect(DeviceStatus.seen(nowMs, now: now) == "Seen recently")
  #expect(DeviceStatus.seen(nowMs - 1.9 * hour, now: now) == "Seen recently")
  #expect(DeviceStatus.seen(nowMs - 5 * hour, now: now) == "Seen 5h ago")
  #expect(DeviceStatus.seen(nowMs - 72 * hour, now: now) == "Seen 3d ago")
  let old = DeviceStatus.seen(nowMs - 20 * 24 * hour, now: now)
  #expect(old?.hasPrefix("Seen ") == true && old?.hasSuffix(" ago") == false)
  #expect(DeviceStatus.seen(0, now: now) == nil)
  #expect(CloudPairingSection.choice(studio).title == "Studio")
}

@Test func theNativeRefusalAndAwayKindsAreCaptured() async {
  let refused = await Task.detached {
    NativeRetainedCapture.capture(
      FixtureNativeEnrollmentFailure(kind: .introductionRefused, introduction: .recentlyDeclined))
  }.value
  #expect(refused.kind == .introductionRefused && refused.introduction == .recentlyDeclined)
  let away = await Task.detached {
    NativeRetainedCapture.capture(FixtureNativeEnrollmentFailure(kind: .away))
  }.value
  #expect(away.kind == .away && away.introduction == nil)
  #expect(NativeNessaCloudAccount.failure(.SignedOut) == .signedOut)
  #expect(NativeNessaCloudAccount.failure(.EndedElsewhere) == .endedElsewhere)
  #expect(NativeNessaCloudAccount.failure(.ClockOff) == .clockOff)
  #expect(NativeNessaCloudAccount.failure(.TooLate) == .tooLate)
  #expect(NativeNessaCloudAccount.failure(.Superseded) == .notFinished)
  #expect(NativeNessaCloudAccount.failure(.NotFinished) == .notFinished)
  #expect(NativeNessaCloudAccount.failure(.RateLimited) == .unreachable)
}

@Test func theNativeAccountAndDevicesAreReadAsTheyAre() {
  #expect(NativeNessaCloudAccount.signIn(.signedOut) == .signedOut)
  #expect(NativeNessaCloudAccount.signIn(.signedIn(account: "u1")) == .signedIn(accountID: "u1"))
  #expect(NativeNessaCloudAccount.signIn(.endedElsewhere(account: "u1")) == .endedElsewhere)
  let device = NativeNessaCloudAccount.device(
    NativeCloudDevice(
      device: "d", signIn: "s", kind: .computer, name: "Studio", isThisPhone: false,
      signedInAtMs: 1, seenAtMs: 2_000, computer: nil))
  #expect(device == CloudDevice(id: "s", kind: .computer, name: "Studio", signedInAtMs: 1, seenAtMs: 2_000))
  #expect(device.mac == nil)
}

// MARK: The Keychain item

@Test func theAccountItemRoundTripsThroughTheKeychain() throws {
  let service = "app.nessa.ios.cloud.tests.\(UUID().uuidString)"
  let keychain = KeychainCloudAccount(service: service)
  defer {
    SecItemDelete(
      [kSecClass: kSecClassGenericPassword, kSecAttrService: service]
        as [CFString: Any] as CFDictionary)
  }
  #expect(try keychain.load() == nil)
  try keychain.save(bytes: Data("first".utf8))
  #expect(try keychain.load() == Data("first".utf8))
  try keychain.save(bytes: Data("second".utf8))
  #expect(try keychain.load() == Data("second".utf8))
}

// MARK: Review fixes

@Test func aMacKnownOnlyThroughItsRelayKeepsItWhenAnAnswerNamesNone() {
  let introduced = LinkedDesktop(
    id: UUID(), name: "Studio", gateway: "ab01", address: "", receiver: "r1", linkedAtMs: 1,
    relay: "relay.nessa.dev:443")
  // Its only way in: an answer naming no relay leaves it.
  #expect(introduced.learning(DesktopReach(tunnel: nil, relay: nil)).relay == "relay.nessa.dev:443")
  #expect(
    introduced.learning(DesktopReach(tunnel: nil, relay: "other:443")).relay == "other:443")
  // A desktop with an address still dials no relay the answer did not name.
  let local = LinkedDesktop(
    id: UUID(), name: "Studio", gateway: "gw", address: "192.168.1.20:47650", receiver: "r1",
    linkedAtMs: 1, relay: "relay.nessa.dev:443")
  #expect(local.learning(DesktopReach(tunnel: nil, relay: nil)).relay == nil)
}

@MainActor @Test func aFailedSignInIsTriedAgainBySigningIn() async {
  let cloud = Cloud()
  await cloud.set(signIn: .unreachable)
  let (model, _) = models(cloud)
  model.signIn()
  await eventually { model.phase == .failed(.unreachable) }
  #expect(model.phase == .failed(.unreachable) && model.signsInAgain(after: .unreachable))
  await cloud.set(signIn: nil)
  model.retry(after: .unreachable)
  await eventually { model.phase == .macs([]) }
  #expect(await cloud.journal == ["sign in Ada's iPhone", "sign in Ada's iPhone", "devices"])
}

@MainActor @Test func aListingThatFailedIsListedAgainWhileSignedIn() async {
  let cloud = Cloud(kept: ada)
  await cloud.set(macs: .failure(.unreachable))
  let (model, _) = models(cloud)
  await model.load()
  model.start()
  await eventually { model.phase == .failed(.unreachable) }
  #expect(!model.signsInAgain(after: .unreachable))
  await cloud.set(macs: .success([]))
  model.retry(after: .unreachable)
  await eventually { model.phase == .macs([]) }
  #expect(await cloud.journal == ["devices", "devices"])
}

@MainActor @Test func startingBeforeTheAccountWasReadReadsItAndLists() async {
  let cloud = Cloud(kept: ada)
  await cloud.set(macs: .success([laptop, studio]))
  let (model, _) = models(cloud)
  // No `load()` first: the launch has not read the account yet.
  model.start()
  await eventually { model.phase == .macs([laptop, studio]) && model.account == ada }
  #expect(model.phase == .macs([laptop, studio]) && model.account == ada)
}

// MARK: Settings

@Test func anAccountGoesByItsNameElseItsEmailsLocalPart() {
  #expect(CloudAccount(id: "u", name: "Ada L", email: "ada@example.com").shortName == "Ada L")
  #expect(CloudAccount(id: "u", email: "ada@example.com").shortName == "ada")
  let unnamed = CloudAccount(id: "u", name: "", email: nil)
  #expect(unnamed.shortName == "Nessa account" && !unnamed.isNamed)
  #expect(CloudAccount(id: "u", name: "Ada", email: "ada@example.com").displayName
    == "ada@example.com")
}

@Test func aKeptMacRemembersItsFingerprintAcrossReach() throws {
  let kept = LinkedDesktop(
    id: UUID(), name: "Studio", gateway: "ab01", address: "", receiver: "r1", linkedAtMs: 1,
    relay: "relay.nessa.dev:443", fingerprint: "F98D 04C0 7851 5FD8")
  #expect(kept.learning(DesktopReach(tunnel: nil, relay: nil)).fingerprint == kept.fingerprint)
  let decoded = try JSONDecoder().decode(
    LinkedDesktop.self, from: try JSONEncoder().encode(kept))
  #expect(decoded == kept)
  // A record kept before fingerprints were kept still reads, with none.
  let older = Data(
    #"{"id":"6E1F5C8A-2B7D-4F0E-9A31-0C5D7E2B8F41","name":"Studio","gateway":"ab01","address":"","receiver":"r1","linkedAtMs":1}"#
      .utf8)
  #expect(try JSONDecoder().decode(LinkedDesktop.self, from: older).fingerprint == nil)
}

@MainActor @Test func settingsListsTheAccountsMacsWithoutMovingThePairingSteps() async {
  let cloud = Cloud(kept: ada)
  await cloud.set(macs: .success([studio]))
  let (model, _) = models(cloud)
  await model.load()
  await model.refresh()
  #expect(model.listedMacs == [studio])
  #expect(model.phase == .signedOut)
  await model.signOut()
  #expect(model.listedMacs.isEmpty)
}

@MainActor @Test func theListShowsEveryDeviceAndOffersOnlyReachableMacs() async {
  let cloud = Cloud(kept: ada)
  let quiet = CloudDevice(id: "s-quiet", kind: .computer, name: "Server", seenAtMs: 9_000)
  await cloud.set(devices: [thisPhone, listed(studio), browser, quiet, listed(laptop)])
  let (model, _) = models(cloud)
  await model.load()
  await model.refresh()
  #expect(model.devices == [thisPhone, listed(studio), browser, quiet, listed(laptop)])
  #expect(model.listedMacs == [laptop, studio])
  #expect(model.unreadyComputers == [quiet])
}

@Test func aComputerListedTwiceIsOneMacAtItsLatestSignIn() {
  func row(_ id: String, relay: String, signedIn: Double, seen: Double) -> CloudDevice {
    CloudDevice(
      id: id, kind: .computer, name: "Studio", signedInAtMs: signedIn, seenAtMs: seen,
      reach: CloudReach(nativeKey: "ab01", relay: relay))
  }
  let earlier = row("s1", relay: "old:443", signedIn: 1, seen: 5_000)
  let latest = row("s2", relay: "new:443", signedIn: 2, seen: 5_000)
  for rows in [[earlier, latest], [latest, earlier]] {
    #expect(CloudDevice.macs(in: rows).map(\.relay) == ["new:443"])
  }
}

@MainActor @Test func aListThatCannotBeReadSaysWhyAndStays() async {
  let cloud = Cloud(kept: ada)
  await cloud.set(devices: [thisPhone, browser])
  let (model, _) = models(cloud)
  await model.refresh()
  #expect(model.devices == [thisPhone, browser] && model.listingFailure == nil)
  await cloud.set(macs: .failure(.clockOff))
  await model.refresh()
  #expect(model.devices == [thisPhone, browser] && model.listingFailure == .clockOff)
  #expect(
    NessaCloudViewModel.listingSentence(.clockOff)
      == NessaCloudViewModel.sentence(NessaCloudFailure.clockOff))
  await cloud.set(devices: [thisPhone])
  await model.refresh()
  #expect(model.devices == [thisPhone] && model.listingFailure == nil)
}

@MainActor @Test func anEarlierListStillCountsWhenTheLaterReadingFailed() async {
  let cloud = Cloud(kept: ada)
  await cloud.set(devices: [thisPhone, browser])
  let (model, _) = models(cloud)
  await model.load()
  let gate = Gate()
  await cloud.hold(listing: gate)
  let earlier = Task { await model.refresh() }
  while await gate.waiting == 0 { await Task.yield() }
  await cloud.set(macs: .failure(.unreachable))
  await model.refresh()
  #expect(model.listingFailure == .unreachable)
  await gate.release()
  await earlier.value
  #expect(model.devices == [thisPhone, browser] && model.listingFailure == nil)
}

@MainActor @Test func stayingSignedOutPutsTheReasonAway() async {
  let cloud = Cloud()
  await cloud.endElsewhere()
  let (model, _) = models(cloud)
  await model.load()
  #expect(model.endedElsewhere)
  await cloud.set(signOut: .storage)
  await model.signOut()
  #expect(model.endedElsewhere && model.problem == .signOut)
  await cloud.set(signOut: nil)
  await model.signOut()
  #expect(!model.endedElsewhere && !model.signedIn && model.problem == nil)
}

@MainActor @Test func removingAComputerSaysWhatGoesForGood() {
  #expect(AccountView.removal(of: listed(studio)).contains("webhook addresses stop for good"))
  #expect(AccountView.removal(of: browser) == "Safari will be signed out of your Nessa account.")
}

@MainActor @Test func anotherDeviceIsRemovedAndThisPhoneIsNot() async {
  let cloud = Cloud(kept: ada)
  await cloud.set(devices: [thisPhone, browser])
  let (model, _) = models(cloud)
  await model.load()
  await model.refresh()
  await model.remove(browser)
  #expect(model.devices == [thisPhone] && model.problem == nil && model.removing.isEmpty)
  await model.remove(thisPhone)
  #expect(model.devices == [thisPhone])
  #expect(await cloud.journal == ["devices", "remove Safari", "devices"])
}

@MainActor @Test func aRemovalThatFailedKeepsTheDeviceAndSaysSo() async {
  let cloud = Cloud(kept: ada)
  await cloud.set(devices: [thisPhone, browser])
  await cloud.set(remove: .unreachable)
  let (model, _) = models(cloud)
  await model.load()
  await model.refresh()
  await model.remove(browser)
  #expect(model.devices == [thisPhone, browser] && model.problem == .remove(.unreachable))
  model.clearProblem()
  #expect(model.problem == nil)
}

@MainActor @Test func aListReadBeforeARemovalDoesNotBringTheDeviceBack() async {
  let cloud = Cloud(kept: ada)
  await cloud.set(devices: [thisPhone, browser])
  let (model, _) = models(cloud)
  await model.load()
  await model.refresh()
  let gate = Gate()
  await cloud.hold(listing: gate)
  let late = Task { await model.refresh() }
  while await gate.waiting == 0 { await Task.yield() }
  await model.remove(browser)
  await gate.release()
  await late.value
  #expect(model.devices == [thisPhone])
}

@MainActor @Test func aListReadBeforeARemovalDoesNotOfferTheMacToPairWith() async {
  let cloud = Cloud(kept: ada)
  await cloud.set(macs: .success([studio]))
  let (model, _) = models(cloud)
  await model.load()
  await model.refresh()
  let gate = Gate()
  await cloud.hold(listing: gate)
  model.findMacs()
  while await gate.waiting == 0 { await Task.yield() }
  await model.remove(listed(studio))
  await gate.release()
  await eventually { !model.busy }
  #expect(model.phase == .macs([]))
  #expect(await !cloud.journal.contains { $0.hasPrefix("introduce") })
}

@MainActor @Test func aListOfTheEarlierPersonIsNotShownAfterSigningOut() async {
  let cloud = Cloud(kept: ada)
  await cloud.set(devices: [thisPhone, browser])
  let (model, _) = models(cloud)
  await model.load()
  let gate = Gate()
  await cloud.hold(listing: gate)
  let late = Task { await model.refresh() }
  while await gate.waiting == 0 { await Task.yield() }
  await model.signOut()
  await gate.release()
  await late.value
  #expect(model.devices.isEmpty && model.listedMacs.isEmpty && !model.signedIn)
  #expect(!model.endedElsewhere)
}

@MainActor @Test func anotherPersonsSignInShowsTheirAccountOnly() async {
  let cloud = Cloud(kept: ada)
  await cloud.set(devices: [thisPhone, browser])
  let (model, _) = models(cloud)
  await model.load()
  await model.refresh()
  let grace = CloudAccount(id: "u2", name: "Grace")
  await cloud.set(who: grace)
  await cloud.set(devices: [thisPhone])
  model.signIn(findingMacs: false)
  await eventually { model.account == grace }
  #expect(model.account == grace && model.devices == [thisPhone])
}

@MainActor @Test func aSignOutThatWasNotSavedKeepsTheAccountAndSaysSo() async {
  let cloud = Cloud(kept: ada)
  await cloud.set(signOut: .storage)
  let (model, _) = models(cloud)
  await model.load()
  await model.signOut()
  #expect(model.signedIn && model.problem == .signOut)
  await cloud.set(signOut: nil)
  await model.signOut()
  #expect(!model.signedIn && model.problem == nil)
}

@MainActor @Test func aWrongClockIsSaidAsThat() {
  #expect(DesktopLinking.failure(NessaCloudFailure.clockOff) == .clockOff)
  #expect(DesktopLinking.failure(NessaCloudFailure.endedElsewhere) == .signedOut)
  // Still signed in: a refused request is not the end of the sign-in.
  #expect(DesktopLinking.failure(NessaCloudFailure.refused) == .other("cloud"))
  #expect(
    DesktopLinkViewModel.sentence(.clockOff)
      == NessaCloudViewModel.sentence(NessaCloudFailure.clockOff))
}

// MARK: Multiple approved Macs

/// A session that holds in `.claimed` until `approve()` is called, so two
/// concurrent introductions can be driven independently.
private actor GatedSession: RetainedSession {
  private var approved = false
  private var waiter: CheckedContinuation<Void, Never>?
  func approve() {
    approved = true
    waiter?.resume()
    waiter = nil
  }
  func localEnrollment() -> RetainedLocalEnrollment? { nil }
  func enroll(code: String) throws -> RetainedEnrollmentReceipt {
    throw RetainedSessionError.invalidArgument
  }
  func retry(code: String) throws -> RetainedRetry { throw RetainedSessionError.invalidArgument }
  func status() async throws -> RetainedStatus {
    if !approved {
      await withCheckedContinuation { waiter = $0 }
    }
    return statusOf(receipt(.active, receiver: "r-gated"))
  }
  func refresh() throws -> RetainedRefresh { throw RetainedSessionError.invalidArgument }
  func cataloguePage(after: RetainedEntryKey?, maximum: UInt32) -> RetainedCataloguePage? { nil }
  func transcript(conversation: String, revision: UUID) throws -> RetainedTranscript {
    throw RetainedSessionError.invalidArgument
  }
  func purgeReceipt(receiver: String) -> RetainedPurge? { nil }
  func close() {}
}

private actor PerMacSessionFactory: RetainedSessionFactory {
  private var queue: [GatedSession]
  init(_ sessions: [GatedSession]) { self.queue = sessions }
  func open(_ location: RetainedSessionLocation) -> any RetainedSession {
    queue.removeFirst()
  }
}

@MainActor @Test func twoMacsApproveConcurrentlyWithPerTargetPhases() async {
  let studioSession = GatedSession()
  let laptopSession = GatedSession()
  let store = Store()
  let linker = DesktopLinking(
    finder: NoFinder(), store: store, locations: Locations(),
    sessions: PerMacSessionFactory([studioSession, laptopSession]),
    pause: { _ in }, now: { 1_000 }, elapsed: { 1_000 })
  let link = DesktopLinkViewModel(linking: linker)
  let cloud = Cloud(kept: ada)

  link.introduce(studio, deviceName: "Phone", through: cloud)
  link.introduce(laptop, deviceName: "Phone", through: cloud)

  await eventually {
    if case .confirming = link.phase(for: studio.id),
      case .confirming = link.phase(for: laptop.id)
    {
      return true
    }
    return false
  }
  #expect(link.busy(for: studio.id) && link.busy(for: laptop.id))

  // Approving Studio finishes it while Laptop is still waiting for approval.
  await studioSession.approve()
  await eventually {
    if case .linked = link.phase(for: studio.id) { return true }
    return false
  }
  #expect(!link.busy(for: studio.id) && link.busy(for: laptop.id))
  #expect(link.linkedDesktops.map(\.name) == ["Studio"])

  // Approving Laptop keeps both Macs in `linkedDesktops`.
  await laptopSession.approve()
  await eventually {
    if case .linked = link.phase(for: laptop.id) { return true }
    return false
  }
  #expect(link.linkedDesktops.map(\.name) == ["Studio", "Laptop"])
  #expect(link.current?.name == "Laptop")
}

@MainActor @Test func switchingCurrentMacPersistsWithoutReApprovalAndUnlinkKeepsTheOther() async {
  let first = LinkedDesktop(
    id: UUID(), name: "Studio", gateway: "ab01", address: "", receiver: "r1",
    linkedAtMs: 1, relay: "relay.nessa.dev:443", nativeKey: "ab01")
  let second = LinkedDesktop(
    id: UUID(), name: "Laptop", gateway: "cd02", address: "", receiver: "r2",
    linkedAtMs: 2, relay: "relay.nessa.dev:443", nativeKey: "cd02")
  let store = Store(desktops: [first, second])
  let prefs = InMemoryChatPreferences()
  let linker = linking(approving(), store: store).0
  let link = DesktopLinkViewModel(linking: linker, preferences: prefs)

  await link.load()
  #expect(link.linkedDesktops == [first, second])
  #expect(link.current == first)

  // Switch to the second Mac without approving again.
  link.select(second.id)
  #expect(link.current == second)

  // A fresh view model restores the persisted current selection.
  let reloaded = DesktopLinkViewModel(linking: linker, preferences: prefs)
  await reloaded.load()
  #expect(reloaded.current == second)

  // Forgetting the current Mac removes only it and falls back to the remaining Mac.
  await reloaded.unlink(id: second.id)
  #expect(reloaded.linkedDesktops == [first])
  #expect(reloaded.current == first)
  #expect(await store.desktops == [first])
}

@MainActor @Test func aCancelledPairingRetriedAtOnceStaysCancellableAndNeverBecomesCurrent() async {
  let home = LinkedDesktop(
    id: UUID(), name: "Home", gateway: "ee05", address: "", receiver: "r-home",
    linkedAtMs: 1, relay: "relay.nessa.dev:443", nativeKey: "ee05")
  let first = GatedSession()
  let second = GatedSession()
  let store = Store(desktops: [home])
  let linker = DesktopLinking(
    finder: NoFinder(), store: store, locations: Locations(),
    sessions: PerMacSessionFactory([first, second]),
    pause: { _ in }, now: { 1_000 }, elapsed: { 1_000 })
  let link = DesktopLinkViewModel(linking: linker)
  await link.load()
  let cloud = Cloud(kept: ada)

  link.introduce(studio, deviceName: "Phone", through: cloud)
  await eventually {
    if case .confirming = link.phase(for: studio.id) { return true }
    return false
  }
  link.reset(for: studio.id)
  link.introduce(studio, deviceName: "Phone", through: cloud)
  await eventually {
    if case .confirming = link.phase(for: studio.id) { return true }
    return false
  }

  // The first, cancelled attempt unwinds while the retry is waiting.
  await first.approve()
  for _ in 0..<50 { await Task.yield() }
  #expect(link.busy(for: studio.id))

  // Closing the sheet must still cancel the retry.
  link.reset(for: studio.id)
  await second.approve()
  for _ in 0..<50 { await Task.yield() }

  #expect(link.current?.id == home.id)
  #expect(link.phase(for: studio.id) == .idle)
}
