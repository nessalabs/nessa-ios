import Foundation

/// The Nessa account development builds show: signed in, with two approved
/// Macs (`MockNessaCloudAccount.pairedMacs`) plus one unapproved Mac. Nothing
/// reaches the network, and introducing this phone to a Mac is refused.
actor MockNessaCloudAccount: NessaCloudAccountPort {
  private static let developmentAccount = CloudAccount(
    userId: "development", email: "you@example.com", username: "you", expired: false)
  private var kept: CloudAccount? = MockNessaCloudAccount.developmentAccount

  /// The primary Mac development builds show as paired, and connected through its relay.
  static let pairedMac = LinkedDesktop(
    id: UUID(uuidString: "6E1F5C8A-2B7D-4F0E-9A31-0C5D7E2B8F41")!, name: "MacBook Air",
    gateway: "development-macbook-air", address: "", receiver: "development",
    linkedAtMs: 0, relay: "relay.nessa.dev:443", fingerprint: "F98D 04C0 7851 5FD8",
    nativeKey: "development-macbook-air")

  /// A second Mac development builds show as already approved, for switching without re-approval.
  static let secondPairedMac = LinkedDesktop(
    id: UUID(uuidString: "2B9A4D7C-8E1F-4C3A-B562-9D1E4F8A3C20")!, name: "Studio",
    gateway: "development-studio", address: "", receiver: "development",
    linkedAtMs: 1, relay: "relay.nessa.dev:443", fingerprint: "A41C 9E72 3B04 8D12",
    nativeKey: "development-studio")

  /// The two Macs development builds start with already approved.
  static let pairedMacs: [LinkedDesktop] = [pairedMac, secondPairedMac]

  func account() async throws -> CloudAccount? { kept }

  func signIn(deviceName: String) async throws -> CloudAccount {
    kept = Self.developmentAccount
    return Self.developmentAccount
  }

  func signOut() async throws { kept = nil }

  func macs() async throws -> [CloudMac] {
    guard kept != nil else { throw NessaCloudFailure.signedOut }
    let now = Date().timeIntervalSince1970 * 1000
    let first = Self.pairedMac
    let second = Self.secondPairedMac
    return [
      CloudMac(
        id: first.nativeKey ?? first.gateway, name: first.name, platform: "macos",
        relay: first.relay, updatedAtMs: now),
      CloudMac(
        id: second.nativeKey ?? second.gateway, name: second.name, platform: "macos",
        relay: second.relay, updatedAtMs: now - 2 * 60_000),
      CloudMac(
        id: "development-mac-mini", name: "Mac mini", platform: "macos", relay: nil,
        updatedAtMs: now - 2 * 3_600_000),
    ]
  }

  func introduce(_ mac: CloudMac, deviceName: String, on session: any RetainedSession)
    async throws -> CloudIntroduction
  {
    throw NessaCloudFailure.unreachable
  }
}
