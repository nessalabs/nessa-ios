import NessaDesignSystem
import SwiftUI

/// Where this phone connects: the approved Macs, the other Macs the Nessa account lists,
/// and the organization when signed in to one. Another Mac can be approved alongside existing
/// ones, and any approved Mac can be chosen as the current Mac without approving again.
struct DevicesView: View {
  var store: MessagesViewModel
  var gateways: GatewaysViewModel
  var desktop: DesktopLinkViewModel
  var organization: OrganizationSignInViewModel
  var cloud: NessaCloudViewModel
  let onMacDetail: (UUID) -> Void
  let onOrganization: () -> Void
  /// Connect to another of the account's Macs; the pairing sheet shows the approval.
  let onConnect: (CloudMac) -> Void
  @State private var confirming: CloudMac?

  private var summary: ConnectionStatusSummary {
    ConnectionStatusSummary.resolve(
      store: store, desktop: desktop.current, organization: organization.organization)
  }

  /// Whether `mac` already has an approval kept on this phone.
  private func isApproved(_ mac: CloudMac) -> Bool {
    desktop.linkedDesktops.contains { ($0.nativeKey ?? $0.gateway) == mac.id }
  }

  /// The account's Macs that are not approved on this phone yet.
  private var otherMacs: [CloudMac] {
    cloud.listedMacs.filter { !isApproved($0) }
  }

  var body: some View {
    SettingsPage(title: "Devices") {
      if !macRows.isEmpty { SettingsSection(header: "Your Macs") { macs } }
      CloudListingNote(cloud: cloud)
      if let signedIn = organization.organization {
        let status = OrganizationStatus.of(signedIn, store: store)
        SettingsSection(header: "Organization") {
          NessaSettingsRow(
            signedIn.name, symbol: "building.2", value: status.label, presence: status.state,
            action: onOrganization)
        }
      }
    }
    .task(id: cloud.account?.id) { await cloud.refresh() }
    .confirmationDialog(
      confirming.map { "Approve \($0.name)?" } ?? "",
      isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
      titleVisibility: .visible,
      presenting: confirming
    ) { mac in
      Button("Continue") { onConnect(mac) }
      Button("Cancel", role: .cancel) {}
    } message: { mac in
      Text("Approve this phone on \(mac.name) to finish.")
    }
  }

  /// One row of the Macs card.
  private enum MacRow: Identifiable {
    case paired(LinkedDesktop)
    /// A gateway this run was pointed at, with no Mac or organization behind it.
    case gateway
    case listed(CloudMac)
    /// Signed in, but it did not say yet where it is reached.
    case unready(CloudDevice)
    case signIn
    case none
    var id: String {
      switch self {
      case .paired(let linked): return "paired-" + linked.id.uuidString
      case .gateway: return "gateway"
      case .listed(let mac): return "mac-" + mac.id
      case .unready(let device): return "unready-" + device.id
      case .signIn: return "sign-in"
      case .none: return "none"
      }
    }
  }

  private var macRows: [MacRow] {
    var rows: [MacRow] = []
    if !desktop.linkedDesktops.isEmpty {
      rows += desktop.linkedDesktops.map(MacRow.paired)
    } else if organization.organization == nil, store.connected || store.reconnectTarget != nil {
      rows.append(.gateway)
    }
    rows += otherMacs.map(MacRow.listed)
    // Nothing says which paired Mac an unready computer is, so it shows only with none paired.
    if desktop.linkedDesktops.isEmpty { rows += cloud.unreadyComputers.map(MacRow.unready) }
    if !cloud.signedIn && cloud.accountAvailable { rows.append(.signIn) }
    if rows.isEmpty, cloud.listingFailure == nil { rows.append(.none) }
    return rows
  }

  private var macs: some View {
    ForEach(Array(macRows.enumerated()), id: \.element.id) { index, row in
      if index > 0 { NessaSettingsDivider() }
      macRow(row)
    }
  }

  @ViewBuilder private func macRow(_ row: MacRow) -> some View {
    switch row {
    case .paired(let linked):
      let isCurrent = linked.id == desktop.current?.id
      let snapshot = gateways.snapshot(for: GatewayEntryKey(linked.id))
      let statusLabel =
        snapshot.map { DeviceStatus.label($0.status) }
        ?? (isCurrent ? DeviceStatus.label(summary) : "Approved")
      let statusPresence =
        snapshot.map { DeviceStatus.presence($0.status) }
        ?? (isCurrent ? summary.state : .disconnected)
      NessaSettingsRow(
        linked.name, symbol: "macbook",
        value: statusLabel,
        presence: statusPresence,
        action: { onMacDetail(linked.id) })
    case .gateway:
      NessaSettingsRow(
        summary.targetName, symbol: "server.rack", value: DeviceStatus.label(summary),
        presence: summary.state)
    case .listed(let mac):
      NessaSettingsRow(
        mac.name, symbol: "display", value: DeviceStatus.seen(mac.seenAtMs),
        presence: .disconnected,
        busy: desktop.busy(for: mac.id),
        action: cloud.available ? { confirming = mac } : nil)
    case .unready(let device):
      NessaSettingsRow(
        device.name, symbol: "display", value: "Not ready yet", presence: .disconnected)
    case .signIn:
      NessaSettingsRow(
        "Sign in to see your Macs", symbol: "person.crop.circle",
        busy: cloud.phase == .signingIn
      ) { cloud.signIn(findingMacs: false) }
    case .none:
      NessaSettingsRow("No Macs yet", symbol: "macbook")
    }
  }
}

/// A device's status in a row's few words.
enum DeviceStatus {
  static func label(_ summary: ConnectionStatusSummary) -> String {
    switch summary.state {
    case .connected: return "Connected"
    case .reconnecting: return "Reconnecting…"
    case .error: return summary.label
    case .disconnected: return "Offline"
    }
  }

  /// Plain, short label for a gateway's live connection state.
  static func label(_ status: GatewayConnectionState) -> String {
    switch status {
    case .connected: return "Connected"
    case .connecting, .identifying: return "Connecting…"
    case .reconnecting: return "Reconnecting…"
    case .asleep: return "Asleep"
    case .unreachable: return "Unreachable"
    case .refused: return "Access refused"
    case .identityChanged: return "Identity changed"
    case .idle: return "Offline"
    }
  }

  /// Maps a gateway's live connection state to the design-system status dot.
  static func presence(_ status: GatewayConnectionState) -> NessaStatusBadge.State {
    switch status {
    case .connected: return .connected
    case .connecting, .identifying, .reconnecting: return .reconnecting
    case .asleep, .unreachable, .idle: return .disconnected
    case .refused, .identityChanged: return .error
    }
  }

  /// When a listed device was last used. Nessa Cloud keeps only the hour, so nothing here
  /// says whether it is awake now.
  static func seen(_ seenAtMs: Double, now: Date = .now) -> String? {
    guard seenAtMs > 0 else { return nil }
    let elapsed = now.timeIntervalSince1970 - seenAtMs / 1000
    if elapsed < recentWindow { return "Seen recently" }
    let age = RelativeAge.short(sinceMs: seenAtMs, now: now)
    return elapsed < datedAfter ? "Seen \(age) ago" : "Seen \(age)"
  }

  /// The symbol of a device on the account's list.
  static func symbol(_ kind: CloudDevice.Kind) -> String {
    switch kind {
    case .computer: return "display"
    case .phone: return "iphone"
    case .browser: return "globe"
    }
  }

  static let recentWindow: TimeInterval = 2 * 3_600
  /// `RelativeAge` names the day from here on.
  static let datedAfter: TimeInterval = 14 * 86_400
}
