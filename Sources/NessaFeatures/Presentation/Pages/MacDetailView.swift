import NessaDesignSystem
import SwiftUI

/// One approved Mac: whether the session is on it, switching to it without
/// approving again, the way it is reached, this phone's key as the Mac
/// approved it, and forgetting it.
struct MacDetailView: View {
  let desktopID: UUID
  var store: MessagesViewModel
  var gateways: GatewaysViewModel
  var desktop: DesktopLinkViewModel
  var organization: OrganizationSignInViewModel
  /// Open the chats this Mac shares.
  let onShowChats: () -> Void
  /// Connect the way in the phone keeps, as the person asked.
  let onConnect: () -> Void
  /// Switch the session to this already-approved Mac without re-approving.
  let onSwitch: () -> Void
  /// The phone has read what it keeps, so Connect knows which way to take.
  let canConnect: Bool
  /// Move the session to the way in the phone now keeps, after this Mac went.
  let onRouteChanged: () -> Void
  /// The Mac is gone from this phone: back to Devices.
  let onForgotten: () -> Void
  @State private var confirmingForget = false

  private var linked: LinkedDesktop? {
    desktop.linkedDesktops.first { $0.id == desktopID }
  }

  private var isCurrent: Bool {
    linked?.id == desktop.current?.id
  }

  private var entryKey: GatewayEntryKey {
    GatewayEntryKey(desktopID)
  }

  private var snapshot: GatewaySnapshot? {
    gateways.snapshot(for: entryKey)
  }

  private var statusLabel: String {
    if let snapshot { return DeviceStatus.label(snapshot.status) }
    return isCurrent ? DeviceStatus.label(summary) : "Approved"
  }

  private var statusPresence: NessaStatusBadge.State {
    if let snapshot { return DeviceStatus.presence(snapshot.status) }
    return isCurrent ? summary.state : .disconnected
  }

  private var isEntryBusy: Bool {
    if isCurrent { return store.busy || store.reconnecting }
    guard let status = snapshot?.status else { return false }
    return status == .connecting || status == .identifying || status == .reconnecting
  }

  private var canShowReconnect: Bool {
    if isCurrent { return !store.connected }
    guard let status = snapshot?.status else { return true }
    return status != .connected && status != .refused
  }

  private var summary: ConnectionStatusSummary {
    ConnectionStatusSummary.resolve(
      store: store, desktop: desktop.current, organization: organization.organization)
  }

  var body: some View {
    SettingsPage(title: linked?.name ?? "Mac") {
      if let linked {
        NessaSettingsCard {
          NessaSettingsRow(
            "Status",
            value: statusLabel,
            presence: statusPresence)
          NessaSettingsDivider(inset: SettingsStyle.plainDividerInset)
          NessaSettingsRow("Route", value: Self.route(linked))
          if let fingerprint = linked.fingerprint {
            NessaSettingsDivider(inset: SettingsStyle.plainDividerInset)
            NessaSettingsRow("This phone", value: fingerprint, monospacedValue: true)
              .textSelection(.enabled)
          }
        }
        NessaSettingsCard {
          if !isCurrent {
            NessaSettingsRow("Use this Mac", action: onSwitch)
            NessaSettingsDivider(inset: SettingsStyle.plainDividerInset)
          }
          NessaSettingsRow("Shared chats", action: onShowChats)
          if canShowReconnect {
            NessaSettingsDivider(inset: SettingsStyle.plainDividerInset)
            NessaSettingsRow(
              "Reconnect", busy: isEntryBusy,
              action: {
                if isCurrent {
                  onConnect()
                } else {
                  Task { await gateways.reconnect(entryKey) }
                }
              }
            )
            .disabled(isEntryBusy || (isCurrent && store.phoneSetupBusy) || !canConnect)
          }
        }
        NessaSettingsCard {
          NessaSettingsRow("Forget This Mac", role: .destructive, busy: store.forgetting) {
            confirmingForget = true
          }
          .disabled(store.forgetting)
        }
        .confirmationDialog(
          "Forget \(linked.name)?", isPresented: $confirmingForget, titleVisibility: .visible
        ) {
          Button("Forget This Mac", role: .destructive) { forget(linked) }
          Button("Cancel", role: .cancel) {}
        } message: {
          Text("This phone stops connecting to \(linked.name) until you approve it again.")
        }
      }
    }
  }

  private func forget(_ linked: LinkedDesktop) {
    let wasCurrent = isCurrent
    Task {
      if wasCurrent {
        // The session lets go of the Mac first, then the Mac is forgotten.
        await store.forget(.desktop(linked)) { await desktop.unlink(id: linked.id) }
        onRouteChanged()
      } else {
        await desktop.unlink(id: linked.id)
        onRouteChanged()
      }
      if !desktop.linkedDesktops.contains(where: { $0.id == linked.id }) { onForgotten() }
    }
  }

  /// How the phone reaches the Mac: through the relay it names, or directly on its network.
  static func route(_ linked: LinkedDesktop) -> String {
    if linked.address.isEmpty { return linked.relay == nil ? "Unknown" : "Relay" }
    return linked.relay == nil ? "Direct" : "Direct, relay away"
  }
}
