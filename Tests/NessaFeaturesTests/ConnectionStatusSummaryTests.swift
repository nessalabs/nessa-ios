import Foundation
import Testing

@testable import NessaFeatures

@MainActor
@Test func connectionStatusSummaryResolvesMacAndOrganizationStates() async {
  let deps = NessaDependencies.development()
  let store = deps.makeMessagesViewModel()

  let desktop = LinkedDesktop(
    id: UUID(), name: "Studio Mac", gateway: "gw-1", address: "192.168.1.5:47650",
    receiver: "r1", linkedAtMs: 1)
  let org = HostedOrganization(origin: "https://nessa.example.com")

  // Disconnected with no route yet
  let idle = ConnectionStatusSummary.resolve(store: store)
  #expect(idle.state == .disconnected)
  #expect(idle.label == "Not connected")
  #expect(!idle.waitingForLink)

  // Disconnected with a paired Mac -> waiting for link, names the Mac
  let waitingMac = ConnectionStatusSummary.resolve(store: store, desktop: desktop)
  #expect(waitingMac.state == .disconnected)
  #expect(waitingMac.targetName == "Studio Mac")
  #expect(waitingMac.waitingForLink)

  // Disconnected with an organization -> waiting for link, names the organization
  let waitingOrg = ConnectionStatusSummary.resolve(store: store, organization: org)
  #expect(waitingOrg.state == .disconnected)
  #expect(waitingOrg.targetName == "nessa.example.com")
  #expect(waitingOrg.waitingForLink)

  // Connected to development gateway: raw mock:// URL is never exposed as the label
  await store.connect(address: "mock://development", credential: "", instance: "dev")
  let connected = ConnectionStatusSummary.resolve(store: store)
  #expect(connected.state == .connected)
  #expect(connected.label == "Connected")
  #expect(!connected.waitingForLink)
}
