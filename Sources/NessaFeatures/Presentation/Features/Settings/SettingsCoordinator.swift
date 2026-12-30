import NessaDesignSystem
import SwiftUI

/// Reads the stores into ``SettingsScreen``'s rows. Each page under Settings is a route of its
/// own, so an opened Duo shows it beside the list and a phone pushes it.
struct SettingsCoordinator: View {
  let gateways: GatewaysViewModel
  let desktop: DesktopLinkViewModel
  let organization: OrganizationSignInViewModel
  let cloud: NessaCloudViewModel
  /// The page beside the list on an opened Duo; nil where the list stands alone.
  let selected: SettingsPlace?
  let onOpen: (SettingsPlace) -> Void

  @AppStorage(NessaAppearance.storageKey) private var appearanceRaw = NessaAppearance.system.rawValue

  private var store: MessagesViewModel { gateways.current }

  var body: some View {
    SettingsScreen(
      overview: SettingsOverviewValue.build(
        accountSummary: cloud.account?.shortName ?? (cloud.accountAvailable ? "Sign in" : nil),
        devicesSummary: desktop.current?.name ?? organization.organization?.name,
        alertsSummary: nil,
        appearance: NessaAppearance(rawValue: appearanceRaw) ?? .system,
        archivedCount: store.archivedConversations.count,
        selectedSection: selected
      ),
      onSelect: onOpen
    )
    .task(id: cloud.account?.id) { await cloud.refresh() }
    .task(id: store.connected) { if store.connected { await store.loadArchived() } }
  }
}

/// The Account page before anyone is signed in.
struct AccountSignInScreen: View {
  /// Why nobody is signed in any more, or why the last try didn’t get anyone in.
  var trouble: String? = nil
  var signingIn = false
  /// Offered once the account was signed out from elsewhere.
  var onStaySignedOut: (() -> Void)? = nil
  let onSignIn: () -> Void

  var body: some View {
    NessaScreenFrame("Account") {
      NessaEmptyPlace(
        icon: .person,
        title: "Sign in to Nessa",
        subtitle: trouble ?? "Sign in to sync your account and list your Macs.",
        actionTitle: signingIn ? "Signing in…" : "Sign in",
        action: onSignIn
      )
      .disabled(signingIn)
    } foot: {
      if let onStaySignedOut {
        NessaMainButton("Stay signed out", variant: .quiet, action: onStaySignedOut)
          .workFoot()
      }
    }
  }
}
