import Foundation
import NessaNative
import Testing

@testable import NessaFeatures

private let studio = CloudMac(
  id: "ab01", name: "Studio", platform: "macos", relay: "relay.nessa.dev:443",
  updatedAtMs: 1_000)
private let laptop = CloudMac(
  id: "cd02", name: "Laptop", platform: "macos", relay: nil, updatedAtMs: 2_000)
private let person = CloudAccount(
  userId: "u1", email: "ada@example.com", username: "ada", expired: false)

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

private func refusal(_ kind: RetainedEnrollmentFailureKind, _ why: IntroductionRefusal? = nil)
  -> RetainedSessionError
{
  RetainedSessionError.session(
    RetainedSessionFailure(
      cache: nil,
      enrollment: RetainedEnrollmentFailure(
        crypto: nil, ioDiagnostic: nil, kind: kind, storage: nil, wire: nil, worker: nil,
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
  var desktop: LinkedDesktop?
  init(desktop: LinkedDesktop? = nil) { self.desktop = desktop }
  func load() -> LinkedDesktop? { desktop }
  func save(_ desktop: LinkedDesktop) { self.desktop = desktop }
  func remove(_ id: UUID) { if desktop?.id == id { desktop = nil } }
  func remember(_ reach: DesktopReach, for id: UUID) {}
  func bind(gatewayID: String, for id: UUID) {
    if let kept = desktop, kept.id == id { desktop = kept.binding(gatewayID: gatewayID) }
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

/// The Nessa account, answering as each test sets it up.
private actor Cloud: NessaCloudAccountPort {
  var kept: CloudAccount?
  var signInResult: Result<CloudAccount, NessaCloudFailure> = .success(person)
  var macsResult: Result<[CloudMac], NessaCloudFailure> = .success([])
  var introduceFailure: (any Error)?
  var journal: [String] = []
  init(kept: CloudAccount? = nil) { self.kept = kept }
  func set(macs: Result<[CloudMac], NessaCloudFailure>) { macsResult = macs }
  func set(signIn: Result<CloudAccount, NessaCloudFailure>) { signInResult = signIn }
  func set(introduceFailure: any Error) { self.introduceFailure = introduceFailure }
  func account() -> CloudAccount? { kept }
  func signIn(deviceName: String) throws -> CloudAccount {
    journal.append("sign in \(deviceName)")
    let account = try signInResult.get()
    kept = account
    return account
  }
  func signOut() {
    journal.append("sign out")
    kept = nil
  }
  func macs() throws -> [CloudMac] {
    journal.append("macs")
    return try macsResult.get()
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
  #expect(await store.desktop == desktop)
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
    #expect(await store.desktop == nil)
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
  await cloud.set(signIn: .failure(.notFinished))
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
  #expect(model.account == person && link.phase == .idle)
  #expect(await cloud.journal == ["sign in Ada's iPhone", "macs"])
}

@MainActor @Test func signingInFromSettingsDoesNotPair() async {
  let cloud = Cloud()
  await cloud.set(macs: .success([studio]))
  let (model, link) = models(cloud)
  model.signIn(findingMacs: false)
  await eventually { model.phase != .signingIn }
  #expect(model.phase == .signedOut && model.signedIn && link.phase == .idle)
  #expect(await cloud.journal == ["sign in Ada's iPhone"])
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
  #expect(desktop.name == "Studio" && link.linked == desktop)
  #expect(await cloud.journal == ["sign in Ada's iPhone", "macs", "introduce Studio as Ada's iPhone"])
}

@MainActor @Test func theFingerprintShowsWhileTheMacDecides() async {
  let cloud = Cloud(kept: person)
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
  let cloud = Cloud(kept: person)
  await cloud.set(macs: .success([laptop, studio]))
  let (model, link) = models(cloud)
  await model.load()
  model.start()
  await eventually { model.phase == .macs([laptop, studio]) }
  #expect(model.phase == .macs([laptop, studio]) && link.phase == .idle)
  model.connect(studio)
  #expect(link.phase == .introducing(studio.gateway))
  await eventually { if case .linked = link.phase { true } else { false } }
  #expect(link.linked?.name == "Studio")
}

@MainActor @Test func aRefusedIntroductionIsToldAndTriedAgain() async {
  let cloud = Cloud(kept: person)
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
  #expect(await cloud.journal.filter { $0 == "macs" }.count == 2)
}

@MainActor @Test func anEndedSignInAsksToSignInAgain() async {
  let cloud = Cloud(kept: CloudAccount(userId: "u1", email: nil, username: "ada", expired: true))
  await cloud.set(macs: .failure(.signedOut))
  let (model, _) = models(cloud)
  await model.load()
  // An expired account starts at the sign-in button rather than listing.
  model.start()
  #expect(model.phase == .signedOut && !model.signedIn)
  model.findMacs()
  await eventually { model.phase == .failed(.signedOut) }
  #expect(model.phase == .failed(.signedOut))
  await cloud.set(macs: .success([]))
  model.recover(from: .signedOut)
  await eventually { model.phase == .macs([]) }
  #expect(await cloud.journal.contains("sign in Ada's iPhone"))
}

@MainActor @Test func signingOutKeepsThePairedMac() async {
  let desktop = LinkedDesktop(
    id: UUID(), name: "Studio", gateway: "ab01", address: "", receiver: "r1", linkedAtMs: 1)
  let store = Store(desktop: desktop)
  let cloud = Cloud(kept: person)
  let (model, link) = models(cloud, store: store)
  await link.load()
  await model.load()
  #expect(model.account == person)
  await model.signOut()
  #expect(model.account == nil && model.phase == .signedOut)
  let kept = await store.desktop
  #expect(link.linked == desktop && kept == desktop)
}

@MainActor @Test func macsReadByNameAndWhenLastSeen() {
  let now = Date(timeIntervalSince1970: 100_000)
  #expect(CloudPairingSection.lastSeen(100_000_000 - 30_000, now: now) == "Seen just now")
  #expect(CloudPairingSection.lastSeen(100_000_000 - 300_000, now: now) == "Seen 5m ago")
  #expect(CloudPairingSection.platform("macos") == "macOS")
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
  #expect(NativeNessaCloudAccount.failure(.Expired) == .signedOut)
  #expect(NativeNessaCloudAccount.failure(.NotFinished) == .notFinished)
  #expect(NativeNessaCloudAccount.failure(.RateLimited) == .unreachable)
}

// MARK: The Keychain item

@Test func theAccountItemRoundTripsThroughTheKeychain() throws {
  let keychain = KeychainCloudAccount(service: "app.nessa.ios.cloud.tests.\(UUID().uuidString)")
  defer { try? keychain.remove() }
  #expect(try keychain.load() == nil)
  try keychain.save(bytes: Data("first".utf8))
  #expect(try keychain.load() == Data("first".utf8))
  try keychain.save(bytes: Data("second".utf8))
  #expect(try keychain.load() == Data("second".utf8))
  try keychain.remove()
  #expect(try keychain.load() == nil)
  // Removing nothing is not a failure.
  try keychain.remove()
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
  await cloud.set(signIn: .failure(.unreachable))
  let (model, _) = models(cloud)
  model.signIn()
  await eventually { model.phase == .failed(.unreachable) }
  #expect(model.phase == .failed(.unreachable) && model.signsInAgain(after: .unreachable))
  await cloud.set(signIn: .success(person))
  model.retry(after: .unreachable)
  await eventually { model.phase == .macs([]) }
  #expect(await cloud.journal == ["sign in Ada's iPhone", "sign in Ada's iPhone", "macs"])
}

@MainActor @Test func aListingThatFailedIsListedAgainWhileSignedIn() async {
  let cloud = Cloud(kept: person)
  await cloud.set(macs: .failure(.unreachable))
  let (model, _) = models(cloud)
  await model.load()
  model.start()
  await eventually { model.phase == .failed(.unreachable) }
  #expect(!model.signsInAgain(after: .unreachable))
  await cloud.set(macs: .success([]))
  model.retry(after: .unreachable)
  await eventually { model.phase == .macs([]) }
  #expect(await cloud.journal == ["macs", "macs"])
}

@MainActor @Test func startingBeforeTheAccountWasReadReadsItAndLists() async {
  let cloud = Cloud(kept: person)
  await cloud.set(macs: .success([laptop, studio]))
  let (model, _) = models(cloud)
  // No `load()` first: the launch has not read the account yet.
  model.start()
  await eventually { model.phase == .macs([laptop, studio]) }
  #expect(model.phase == .macs([laptop, studio]) && model.account == person)
}

// MARK: Settings

@Test func anAccountGoesByItsUsernameElseItsEmailsLocalPart() {
  #expect(CloudAccount(userId: "u", email: "ada@example.com", username: "ada_l", expired: false)
    .shortName == "ada_l")
  #expect(CloudAccount(userId: "u", email: "ada@example.com", username: nil, expired: false)
    .shortName == "ada")
  #expect(CloudAccount(userId: "u", email: nil, username: "", expired: false)
    .shortName == "Nessa account")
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
  let cloud = Cloud(kept: person)
  await cloud.set(macs: .success([studio]))
  let (model, _) = models(cloud)
  await model.load()
  await model.refreshMacs()
  #expect(model.listedMacs == [studio])
  #expect(model.phase == .signedOut)
  await model.signOut()
  #expect(model.listedMacs.isEmpty)
}

@MainActor @Test func aListedMacIsAwakeOnlyWhileRecentlyHeardFrom() {
  let now = Date(timeIntervalSince1970: 100_000)
  let fresh = CloudMac(id: "a", name: "A", platform: "macos", relay: nil, updatedAtMs: 99_900_000)
  let stale = CloudMac(id: "b", name: "B", platform: "macos", relay: nil, updatedAtMs: 90_000_000)
  #expect(DeviceStatus.listed(fresh, now: now) == "Available")
  #expect(DeviceStatus.listed(stale, now: now) == "Asleep")
}
