import NessaDesignSystem
import SwiftUI

/// The paired Mac: whether the session is on it, the way it is reached, this phone's key as
/// the Mac approved it, and forgetting it.
struct MacDetailView: View {
  var store: MessagesViewModel
  var desktop: DesktopLinkViewModel
  var organization: OrganizationSignInViewModel
  /// Open the chats the Mac shares.
  let onShowChats: () -> Void
  /// Connect the way in the phone keeps, as the person asked.
  let onConnect: () -> Void
  /// The phone has read what it keeps, so Connect knows which way to take.
  let canConnect: Bool
  /// Move the session to the way in the phone now keeps, after the Mac went.
  let onRouteChanged: () -> Void
  /// The Mac is gone from this phone: back to Devices.
  let onForgotten: () -> Void
  @State private var confirmingForget = false

  private var summary: ConnectionStatusSummary {
    ConnectionStatusSummary.resolve(
      store: store, desktop: desktop.linked, organization: organization.organization)
  }

  var body: some View {
    SettingsPage(title: desktop.linked?.name ?? "Mac") {
      if let linked = desktop.linked {
        NessaSettingsCard {
          NessaSettingsRow("Status", value: DeviceStatus.label(summary), presence: summary.state)
          NessaSettingsDivider(inset: SettingsStyle.plainDividerInset)
          NessaSettingsRow("Route", value: Self.route(linked))
          if let fingerprint = linked.fingerprint {
            NessaSettingsDivider(inset: SettingsStyle.plainDividerInset)
            NessaSettingsRow("This phone", value: fingerprint, monospacedValue: true)
              .textSelection(.enabled)
          }
        }
        NessaSettingsCard {
          NessaSettingsRow("Shared chats", action: onShowChats)
          if !store.connected {
            NessaSettingsDivider(inset: SettingsStyle.plainDividerInset)
            NessaSettingsRow(
              "Reconnect", busy: store.busy || store.reconnecting, action: onConnect
            )
            .disabled(store.busy || store.phoneSetupBusy || !canConnect)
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
          Text("This phone stops connecting to \(linked.name) until you connect it again.")
        }
      }
    }
  }

  private func forget(_ linked: LinkedDesktop) {
    Task {
      // The session lets go of the Mac first, then the Mac is forgotten.
      await store.forget(.desktop(linked)) { await desktop.unlink() }
      onRouteChanged()
      if desktop.linked == nil { onForgotten() }
    }
  }

  /// How the phone reaches the Mac: through the relay it names, or directly on its network.
  static func route(_ linked: LinkedDesktop) -> String {
    if linked.address.isEmpty { return linked.relay == nil ? "Unknown" : "Relay" }
    return linked.relay == nil ? "Direct" : "Direct, relay away"
  }
}
