import Foundation
import Testing

@testable import NessaFeatures

@Suite struct WayInTests {
  private let organization = HostedOrganization(origin: "https://nessa.example.com")
  private let desktop = LinkedDesktop(
    id: UUID(), name: "Studio", gateway: "gateway", address: "192.0.2.4:7777",
    receiver: "receiver", linkedAtMs: 1)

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
