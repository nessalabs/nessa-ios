import NessaDesignSystem
import SwiftUI

/// Coordinates Settings across phone and Duo: connects stores and `@AppStorage(NessaAppearance.storageKey)`
/// to ``SettingsScreen`` and ``AppearanceScreen``, and bridges the existing Account, Devices,
/// Alerts, Archived Chats, and About views.
struct SettingsCoordinator: View {
  let gateways: GatewaysViewModel
  let desktop: DesktopLinkViewModel
  let organization: OrganizationSignInViewModel
  let cloud: NessaCloudViewModel
  let alerts: WorkAlertsModel
  let isSplitLayout: Bool
  var onBack: (() -> Void)? = nil
  let onOpenSection: ((SettingsSection) -> Void)?
  let onMacDetail: (UUID) -> Void
  let onOrganization: () -> Void
  let onConnectMac: (CloudMac) -> Void
  let onOpenArchivedChat: (String) -> Void

  @AppStorage(NessaAppearance.storageKey) private var appearanceRaw = NessaAppearance.system.rawValue
  @State private var selectedSection: SettingsSection = .account

  private var store: MessagesViewModel { gateways.current }

  private var appearanceBinding: Binding<NessaAppearance> {
    Binding(
      get: { NessaAppearance(rawValue: appearanceRaw) ?? .system },
      set: { appearanceRaw = $0.rawValue }
    )
  }

  var body: some View {
    let appearance = appearanceBinding.wrappedValue
    let overview = SettingsOverviewValue.build(
      accountSummary: cloud.account?.shortName ?? (cloud.accountAvailable ? "Sign in" : nil),
      devicesSummary: desktop.current?.name ?? organization.organization?.name,
      alertsSummary: nil,
      appearance: appearance,
      archivedCount: store.archivedConversations.count,
      selectedSection: isSplitLayout ? selectedSection : nil
    )

    SettingsScreen(
      overview: overview,
      isSplitLayout: isSplitLayout,
      onBack: onBack,
      onSelect: { section in
        selectedSection = section
        onOpenSection?(section)
      }
    ) {
      detailView(for: selectedSection)
    }
    .task(id: cloud.account?.id) { await cloud.refresh() }
    .task(id: store.connected) { if store.connected { await store.loadArchived() } }
  }

  @ViewBuilder
  private func detailView(for section: SettingsSection) -> some View {
    switch section {
    case .account:
      if cloud.account != nil {
        AccountView(cloud: cloud) {
          selectedSection = .devices
        }
      } else {
        NessaScreenFrame("Account") {
          NessaEmptyPlace(
            icon: .agents,
            title: "Sign in to Nessa",
            subtitle: "Sign in to sync your account and list your Macs.",
            actionTitle: "Sign in",
            action: { cloud.signIn(findingMacs: false) }
          )
        }
      }

    case .devices:
      DevicesView(
        store: store,
        gateways: gateways,
        desktop: desktop,
        organization: organization,
        cloud: cloud,
        onMacDetail: onMacDetail,
        onOrganization: onOrganization,
        onConnect: onConnectMac
      )

    case .alerts:
      WorkAlertsView(alerts: alerts)

    case .appearance:
      AppearanceScreen(appearance: appearanceBinding)

    case .archivedChats:
      ArchivedChatsView(store: store, onOpen: onOpenArchivedChat)

    case .about:
      AboutView()
    }
  }
}
