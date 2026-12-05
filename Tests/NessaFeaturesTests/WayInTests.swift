import Foundation
import Testing

@testable import NessaFeatures

private let organization = HostedOrganization(origin: "https://nessa.example.com")
private let desktop = LinkedDesktop(
  id: UUID(), name: "Studio", gateway: "gateway", address: "192.0.2.4:7777",
  receiver: "receiver", linkedAtMs: 1)

@Suite struct WayInOrderTests {
  @Test func theOrganizationComesBeforeThePairedMac() {
    #expect(WayIn.of(organization: organization, desktop: desktop) == .organization(organization))
  }

  @Test func signingOutFallsBackToThePairedMac() {
    #expect(WayIn.of(organization: nil, desktop: desktop) == .desktop(desktop))
  }

  @Test func withNeitherTheSavedAddressIsTheWayIn() {
    #expect(WayIn.of(organization: nil, desktop: nil) == .saved)
  }
}

private actor Opened {
  var organizations = 0
  var desktops = 0
  func organization() { organizations += 1 }
  func desktop() { desktops += 1 }
}

private struct Unreachable: Error {}

private struct HostedOpener: HostedProductOpening {
  let opened: Opened
  func open(_ organization: HostedOrganization, instance: String) async throws
    -> any GatewayProductExchange
  {
    await opened.organization()
    throw Unreachable()
  }
}

private struct LinkedOpener: LinkedProductOpening {
  let opened: Opened
  func open(_ desktop: LinkedDesktop, instance: String) async throws
    -> any GatewayProductExchange
  {
    await opened.desktop()
    throw Unreachable()
  }
}

private actor AddressGateway: MessagingRepository {
  var connections: [String] = []
  func connect(address: String, credential: String, instance: String) async throws {
    connections.append(address)
  }
  func list() throws -> NessaConversationList { try empty() }
  func listArchived() throws -> NessaConversationList { try empty() }
  func setArchived(_ archived: Bool, conversationID: String) {}
  func read(_ id: String) throws -> NessaConversationView {
    try JSONDecoder().decode(
      NessaConversationView.self,
      from: Data(
        "{\"conversationId\":\"\(id)\",\"messages\":[],\"permissions\":[],\"truncated\":false}"
          .utf8))
  }
  func create(agent: String?, model: String?) -> String { "new" }
  func send(_ text: String, attachments: [DraftAttachment], conversationID: String) -> String {
    "turn"
  }
  func answer(_ permission: NessaPermission, option: NessaPermission.Option, conversationID: String)
  {}
  func delete(_ conversationID: String) {}
  func imageData(for attachment: NessaStoredAttachment) -> Data? { nil }
  func disconnect() {}
  private func empty() throws -> NessaConversationList {
    try JSONDecoder().decode(
      NessaConversationList.self, from: Data("{\"conversations\":[],\"complete\":true}".utf8))
  }
}

private struct SavedCredential: NessaCredentialStoring {
  func load() -> String? { "saved-secret" }
  func save(_ credential: String) {}
}

@MainActor private func model(_ gateway: AddressGateway) -> MessagesViewModel {
  let preferences = InMemoryChatPreferences()
  preferences.save(["address": "saved", "instance": "phone"], forKey: "nessa.connection.saved")
  return MessagesViewModel(
    service: MessagingService(repository: gateway),
    credentials: SavedCredential(), preferences: preferences)
}

@Test @MainActor func signingOutWithNoMacLeavesAutomaticConnectionOnAndDialsTheSavedAddress()
  async
{
  let gateway = AddressGateway()
  let opened = Opened()
  let store = model(gateway)
  let hosted = HostedOpener(opened: opened)
  await store.enter(
    .organization(organization), address: "saved", instance: "phone", hosted: hosted,
    linked: nil)
  #expect(store.hostedOrigin == organization.origin)
  await store.leave(.organization(organization))
  await store.enter(.saved, address: "saved", instance: "phone", hosted: hosted, linked: nil)
  #expect(store.automaticConnectionEnabled)
  #expect(store.hostedOrigin == nil)
  #expect(await gateway.connections == ["saved"])
  #expect(store.savedReconnectGatewayAddress != organization.origin)
}

@Test @MainActor func aMacWhoseForgettingFailedIsEnteredAgain() async {
  let gateway = AddressGateway()
  let opened = Opened()
  let store = model(gateway)
  let linked = LinkedOpener(opened: opened)
  await store.enter(
    .desktop(desktop), address: "saved", instance: "phone", hosted: nil, linked: linked)
  await store.leave(.desktop(desktop))
  #expect(store.linkedDesktopID == nil)
  await store.enter(
    .desktop(desktop), address: "saved", instance: "phone", hosted: nil, linked: linked)
  #expect(await opened.desktops == 2)
}

@Test @MainActor func forgettingAMacTheSessionIsNotOnLeavesTheOrganizationAlone() async {
  let gateway = AddressGateway()
  let opened = Opened()
  let store = model(gateway)
  let hosted = HostedOpener(opened: opened)
  let linked = LinkedOpener(opened: opened)
  await store.enter(
    .organization(organization), address: "saved", instance: "phone", hosted: hosted,
    linked: linked)
  await store.leave(.desktop(desktop))
  #expect(store.hostedOrigin == organization.origin)
  await store.enter(
    .organization(organization), address: "saved", instance: "phone", hosted: hosted,
    linked: linked)
  #expect(await opened.organizations == 1)
}

@Test @MainActor func aWayInWithNoWayToOpenItIsNotRecordedAsTaken() async {
  let gateway = AddressGateway()
  let opened = Opened()
  let store = model(gateway)
  await store.enter(
    .organization(organization), address: "saved", instance: "phone", hosted: nil, linked: nil)
  await store.enter(
    .organization(organization), address: "saved", instance: "phone",
    hosted: HostedOpener(opened: opened), linked: nil)
  #expect(await opened.organizations == 1)
}
@Test @MainActor func signingOutOfTheOrganizationFallsBackToThePairedMac() async {
  let gateway = AddressGateway()
  let opened = Opened()
  let store = model(gateway)
  let hosted = HostedOpener(opened: opened)
  let linked = LinkedOpener(opened: opened)
  await store.enter(
    .organization(organization), address: "saved", instance: "phone", hosted: hosted,
    linked: linked)
  await store.leave(.organization(organization))
  #expect(store.hostedOrigin == nil)
  await store.enter(
    .desktop(desktop), address: "saved", instance: "phone", hosted: hosted, linked: linked)
  #expect(await opened.desktops == 1)
  #expect(store.linkedDesktopID == desktop.id && store.hostedOrigin == nil)
}

@Test @MainActor func leavingAWayStillBeingEnteredStopsItBeforeItOpens() async {
  let gateway = AddressGateway()
  let opened = Opened()
  let store = model(gateway)
  let hosted = HostedOpener(opened: opened)
  let entering = Task {
    await store.enter(
      .organization(organization), address: "saved", instance: "phone", hosted: hosted,
      linked: nil)
  }
  while store.takenWay != .organization(organization) { await Task.yield() }
  await store.leave(.organization(organization))
  await entering.value
  #expect(await opened.organizations == 0)
  #expect(store.hostedOrigin == nil)
}

@Test @MainActor func afterDisconnectOnlyASignInTheyJustMadeConnects() async {
  let gateway = AddressGateway()
  let opened = Opened()
  let store = model(gateway)
  let hosted = HostedOpener(opened: opened)
  await store.manualDisconnect()
  await store.enter(
    .organization(organization), address: "saved", instance: "phone", hosted: hosted,
    linked: nil)
  #expect(await opened.organizations == 0)
  await store.enter(
    .organization(organization), address: "saved", instance: "phone", hosted: hosted,
    linked: nil, explicit: true)
  #expect(await opened.organizations == 1)
}

@Test @MainActor func noWayInIsTakenWhileItsRecordIsBeingRemoved() async {
  let gateway = AddressGateway()
  let opened = Opened()
  let store = model(gateway)
  let linked = LinkedOpener(opened: opened)
  await store.enter(
    .desktop(desktop), address: "saved", instance: "phone", hosted: nil, linked: linked)
  await store.forget(.desktop(desktop)) {
    await store.enter(
      .desktop(desktop), address: "saved", instance: "phone", hosted: nil, linked: linked,
      explicit: true)
  }
  #expect(await opened.desktops == 1)
  #expect(store.linkedDesktopID == nil)
  await store.enter(
    .desktop(desktop), address: "saved", instance: "phone", hosted: nil, linked: linked)
  #expect(await opened.desktops == 2)
}

@Test func aRecordChangedUnderTheSameIdNamesTheSameWay() {
  let moved = LinkedDesktop(
    id: desktop.id, name: "Studio", gateway: "gateway", address: "198.51.100.7:7777",
    receiver: "receiver", linkedAtMs: 2)
  #expect(WayIn.desktop(moved).names(.desktop(desktop)))
  #expect(WayIn.desktop(moved) != .desktop(desktop))
  #expect(!WayIn.organization(organization).names(.desktop(desktop)))
}

@Test @MainActor func connectAsksAgainForTheWayInThatDidNotConnect() async {
  let gateway = AddressGateway()
  let opened = Opened()
  let store = model(gateway)
  let hosted = HostedOpener(opened: opened)
  await store.enter(
    .organization(organization), address: "saved", instance: "phone", hosted: hosted,
    linked: nil)
  await store.enter(
    .organization(organization), address: "saved", instance: "phone", hosted: hosted,
    linked: nil, explicit: true)
  #expect(await opened.organizations == 2)
}

@Test @MainActor func tryAgainTakesTheWayInThatWaitedWhileAutomaticConnectionWasOff() async {
  let gateway = AddressGateway()
  let opened = Opened()
  let store = model(gateway)
  let linked = LinkedOpener(opened: opened)
  await store.manualDisconnect()
  await store.enter(
    .desktop(desktop), address: "saved", instance: "phone", hosted: nil, linked: linked)
  #expect(await opened.desktops == 0)
  await store.reconnectLinked()
  #expect(await opened.desktops == 1)
}

@Test @MainActor func theSameWayInAgainIsNotASecondConnection() async {
  let gateway = AddressGateway()
  let opened = Opened()
  let store = model(gateway)
  let hosted = HostedOpener(opened: opened)
  for _ in 0..<2 {
    await store.enter(
      .organization(organization), address: "saved", instance: "phone", hosted: hosted,
      linked: nil)
  }
  #expect(await opened.organizations == 1)
}
