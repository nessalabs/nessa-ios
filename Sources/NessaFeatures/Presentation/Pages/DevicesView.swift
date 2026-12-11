import NessaDesignSystem
import SwiftUI

/// Where this phone connects: the paired Mac, the other Macs the Nessa account lists, and the
/// organization when signed in to one. Another Mac is connected through the account, and
/// replaces the paired one once its owner approves this phone there.
struct DevicesView: View {
  var store: MessagesViewModel
  var desktop: DesktopLinkViewModel
  var organization: OrganizationSignInViewModel
  var cloud: NessaCloudViewModel
  let onPairedMac: () -> Void
  let onOrganization: () -> Void
  /// Connect to another of the account's Macs; the pairing sheet shows the approval.
  let onConnect: (CloudMac) -> Void
  @State private var confirming: CloudMac?

  private var summary: ConnectionStatusSummary {
    ConnectionStatusSummary.resolve(
      store: store, desktop: desktop.linked, organization: organization.organization)
  }

  /// The account's Macs other than the paired one.
  private var otherMacs: [CloudMac] {
    guard cloud.signedIn else { return [] }
    return cloud.listedMacs.filter { $0.id != desktop.linked?.gateway }
  }

  var body: some View {
    SettingsPage(title: "Devices") {
      SettingsSection(header: "Your Macs") { macs }
      if let signedIn = organization.organization {
        let status = OrganizationStatus.of(signedIn, store: store)
        SettingsSection(header: "Organization") {
          NessaSettingsRow(
            signedIn.name, symbol: "building.2", value: status.label, presence: status.state,
            action: onOrganization)
        }
      }
    }
    .task(id: cloud.account?.userId) { await cloud.refreshMacs() }
    .confirmationDialog(
      confirming.map { "Connect to \($0.name)?" } ?? "",
      isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
      titleVisibility: .visible,
      presenting: confirming
    ) { mac in
      Button("Connect") { onConnect(mac) }
      Button("Cancel", role: .cancel) {}
    } message: { mac in
      if let linked = desktop.linked {
        Text("\(mac.name) replaces \(linked.name) on this phone once you approve it on \(mac.name).")
      } else {
        Text("Approve this phone on \(mac.name) to finish.")
      }
    }
  }

  /// One row of the Macs card.
  private enum MacRow: Identifiable {
    case paired(LinkedDesktop)
    /// A gateway this run was pointed at, with no Mac or organization behind it.
    case gateway
    case listed(CloudMac)
    case signIn
    case none
    var id: String {
      switch self {
      case .paired: return "paired"
      case .gateway: return "gateway"
      case .listed(let mac): return "mac-" + mac.id
      case .signIn: return "sign-in"
      case .none: return "none"
      }
    }
  }

  private var macRows: [MacRow] {
    var rows: [MacRow] = []
    if let linked = desktop.linked {
      rows.append(.paired(linked))
    } else if organization.organization == nil, store.connected || store.reconnectTarget != nil {
      rows.append(.gateway)
    }
    rows += otherMacs.map(MacRow.listed)
    if !cloud.signedIn && cloud.accountAvailable { rows.append(.signIn) }
    if rows.isEmpty { rows.append(.none) }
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
      NessaSettingsRow(
        linked.name, symbol: "macbook", value: DeviceStatus.label(summary),
        presence: summary.state, action: onPairedMac)
    case .gateway:
      NessaSettingsRow(
        summary.targetName, symbol: "server.rack", value: DeviceStatus.label(summary),
        presence: summary.state)
    case .listed(let mac):
      NessaSettingsRow(
        mac.name, symbol: "display", value: DeviceStatus.listed(mac),
        presence: .disconnected,
        action: cloud.available ? { confirming = mac } : nil)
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

  /// A Mac the account lists but this phone is not paired with: awake when the directory
  /// heard from it in the last few minutes, else asleep.
  static func listed(_ mac: CloudMac, now: Date = .now) -> String {
    let age = now.timeIntervalSince1970 - mac.updatedAtMs / 1000
    return mac.updatedAtMs > 0 && age < awakeWindow ? "Available" : "Asleep"
  }

  static let awakeWindow: TimeInterval = 5 * 60
}
