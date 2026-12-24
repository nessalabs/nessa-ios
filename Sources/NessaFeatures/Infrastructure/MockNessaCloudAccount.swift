import Foundation

/// The Nessa account development builds show: signed in, with two approved
/// Macs (`MockNessaCloudAccount.pairedMacs`), one unapproved Mac, a second
/// phone and a browser. Nothing reaches the network, and introducing this phone
/// to a Mac is refused.
actor MockNessaCloudAccount: NessaCloudAccountPort {
  private static let developmentAccount = CloudAccount(
    id: "development", name: "you", email: "you@example.com")
  private var kept = CloudSignIn.signedIn(accountID: MockNessaCloudAccount.developmentAccount.id)
  private var removed: Set<CloudDevice.ID> = []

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

  func current() async throws -> CloudSignIn { kept }

  func signIn(deviceName: String) async throws {
    kept = .signedIn(accountID: Self.developmentAccount.id)
  }

  func signOut() async throws { kept = .signedOut }

  func person() async throws -> CloudAccount {
    try requireSignIn()
    return Self.developmentAccount
  }

  func devices() async throws -> CloudDeviceList {
    try requireSignIn()
    let now = Date().timeIntervalSince1970 * 1000
    let hour = 3_600_000.0
    let paired = Self.pairedMacs.map { mac in
      CloudDevice(
        id: "sign-in-" + mac.gateway, kind: .computer, name: mac.name, seenAtMs: now,
        reach: CloudReach(nativeKey: mac.gateway, relay: "relay.nessa.dev:443"))
    }
    let others = [
      CloudDevice(
        id: "sign-in-this-phone", kind: .phone, name: "iPhone", isThisPhone: true, seenAtMs: now),
      CloudDevice(
        id: "sign-in-mac-mini", kind: .computer, name: "Mac mini", seenAtMs: now - 5 * hour,
        reach: CloudReach(nativeKey: "development-mac-mini", relay: "relay.nessa.dev:443")),
      CloudDevice(
        id: "sign-in-old-phone", kind: .phone, name: "Old iPhone", seenAtMs: now - 40 * 24 * hour),
      CloudDevice(
        id: "sign-in-browser", kind: .browser, name: "Safari", seenAtMs: now - 26 * hour),
    ]
    return CloudDeviceList(
      accountID: Self.developmentAccount.id,
      devices: (paired + others).filter { !removed.contains($0.id) })
  }

  func remove(_ device: CloudDevice) async throws {
    try requireSignIn()
    removed.insert(device.id)
  }

  func introduce(_ mac: CloudMac, deviceName: String, on session: any RetainedSession)
    async throws -> CloudIntroduction
  {
    throw NessaCloudFailure.unreachable
  }

  private func requireSignIn() throws {
    guard case .signedIn = kept else { throw NessaCloudFailure.signedOut }
  }
}
