import Foundation

/// The Nessa account development builds show: signed in, with two Macs, one of
/// them the paired Mac (`MockNessaCloudAccount.pairedMac`). Nothing reaches the
/// network, and introducing this phone to a Mac is refused.
actor MockNessaCloudAccount: NessaCloudAccountPort {
  private static let developmentAccount = CloudAccount(
    userId: "development", email: "you@example.com", username: "you", expired: false)
  private var kept: CloudAccount? = MockNessaCloudAccount.developmentAccount

  /// The Mac development builds show as paired, and connected through its relay.
  static let pairedMac = LinkedDesktop(
    id: UUID(uuidString: "6E1F5C8A-2B7D-4F0E-9A31-0C5D7E2B8F41")!, name: "MacBook Air",
    gateway: "development-macbook-air", address: "", receiver: "development",
    linkedAtMs: 0, relay: "relay.nessa.dev:443", fingerprint: "F98D 04C0 7851 5FD8")

  func account() async throws -> CloudAccount? { kept }

  func signIn(deviceName: String) async throws -> CloudAccount {
    kept = Self.developmentAccount
    return Self.developmentAccount
  }

  func signOut() async throws { kept = nil }

  func macs() async throws -> [CloudMac] {
    guard kept != nil else { throw NessaCloudFailure.signedOut }
    let now = Date().timeIntervalSince1970 * 1000
    let paired = Self.pairedMac
    return [
      CloudMac(
        id: paired.gateway, name: paired.name, platform: "macos", relay: paired.relay,
        updatedAtMs: now),
      CloudMac(
        id: "development-studio", name: "Studio", platform: "macos", relay: nil,
        updatedAtMs: now - 2 * 3_600_000),
    ]
  }

  func introduce(_ mac: CloudMac, deviceName: String, on session: any RetainedSession)
    async throws -> CloudIntroduction
  {
    throw NessaCloudFailure.unreachable
  }
}
