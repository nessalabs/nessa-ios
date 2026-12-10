import Foundation
import NessaDesignSystem

/// Single source of truth for how the phone's current connection state and
/// target are described across Home, Sidebar, Settings, Connection, and chats.
struct ConnectionStatusSummary: Equatable {
  let state: NessaStatusBadge.State
  let label: String
  let targetName: String
  let waitingForLink: Bool

  @MainActor
  static func resolve(
    store: MessagesViewModel,
    desktop: LinkedDesktop? = nil,
    organization: HostedOrganization? = nil
  ) -> ConnectionStatusSummary {
    let activeTarget = targetLabel(store: store, desktop: desktop, organization: organization)

    if store.connected {
      return ConnectionStatusSummary(
        state: .connected,
        label: activeTarget ?? "Connected",
        targetName: activeTarget ?? "Nessa",
        waitingForLink: false
      )
    }

    if store.accessRevoked {
      return ConnectionStatusSummary(
        state: .error,
        label: "Access revoked",
        targetName: activeTarget ?? "Nessa",
        waitingForLink: false
      )
    }

    let hasRoute = desktop != nil || organization != nil || store.reconnectTarget != nil
    let waiting = store.reconnecting || hasRoute

    if store.reconnecting || store.busy {
      return ConnectionStatusSummary(
        state: .reconnecting,
        label: "Reconnecting…",
        targetName: activeTarget ?? "Nessa",
        waitingForLink: waiting
      )
    }

    return ConnectionStatusSummary(
      state: .disconnected,
      label: hasRoute ? "Disconnected" : "Not connected",
      targetName: activeTarget ?? "Nessa",
      waitingForLink: waiting
    )
  }

  @MainActor
  private static func targetLabel(
    store: MessagesViewModel,
    desktop: LinkedDesktop?,
    organization: HostedOrganization?
  ) -> String? {
    if let organization, store.hostedOrigin == organization.origin {
      return organization.name
    }
    if let desktop, store.linkedDesktopID == desktop.id {
      return desktop.name
    }
    if let target = store.reconnectTarget, !target.isEmpty, !isRawSchemeURL(target) {
      return target
    }
    if let organization {
      return organization.name
    }
    if let desktop {
      return desktop.name
    }
    return nil
  }

  private static func isRawSchemeURL(_ value: String) -> Bool {
    value.hasPrefix("mock://") || value.hasPrefix("ws://") || value.hasPrefix("wss://")
  }
}
