import NessaDesignSystem
import SwiftUI

/// The person's settings, opened from their disc at the sidebar's foot: the Nessa account,
/// the organization when signed in to one, then the devices, archived chats and About.
struct NessaSettingsView: View {
  var store: MessagesViewModel
  var desktop: DesktopLinkViewModel
  var organization: OrganizationSignInViewModel
  var cloud: NessaCloudViewModel
  let onAccount: () -> Void
  let onOrganization: () -> Void
  let onDevices: () -> Void
  let onAlerts: () -> Void
  let onArchived: () -> Void
  let onAbout: () -> Void
  /// The page open beside this one on an opened Duo.
  var shown: NessaRoute? = nil
  @Environment(\.nessaScreenPlacement) private var column

  private var summary: ConnectionStatusSummary {
    ConnectionStatusSummary.resolve(
      store: store, desktop: desktop.current, organization: organization.organization)
  }

  var body: some View {
    SettingsPage(title: "Settings") {
      if cloud.accountAvailable {
        NessaSettingsCard {
          accountRow
          if cloud.endedElsewhere {
            NessaSettingsDivider(inset: SettingsStyle.plainDividerInset)
            NessaSettingsRow("Stay Signed Out") { Task { await cloud.signOut() } }
          }
        }
        if let note = accountNote { SettingsNote(note) }
      }
      if let signedIn = organization.organization {
        NessaSettingsCard {
          NessaSettingsIdentityRow(
            signedIn.name, detail: "Organization account", mark: .symbol("building.2"),
            chosen: shown == .organization, action: onOrganization)
        }
      }
      NessaSettingsCard {
        NessaSettingsRow(
          "Devices", symbol: "laptopcomputer.and.iphone",
          // A column leaves room for a letter or two of the name; its dot stays.
          value: column == .list ? nil : devicesValue,
          presence: devicesValue == nil ? nil : summary.state, chosen: shown == .devices,
          action: onDevices)
        NessaSettingsDivider()
        NessaSettingsRow(
          "Alerts", symbol: "bell", chosen: shown == .alerts, action: onAlerts)
        NessaSettingsDivider()
        NessaSettingsRow(
          "Archived chats", symbol: "archivebox", value: archivedValue, action: onArchived)
      }
      NessaSettingsCard {
        NessaSettingsRow(
          "About", symbol: "info.circle", chosen: shown == .about, action: onAbout)
      }
    }
    .task(id: cloud.account?.id) { await cloud.refresh() }
    .task(id: store.connected) { if store.connected { await store.loadArchived() } }
  }

  /// Signed in: the account's page. Signed out: signing in, without pairing a Mac.
  @ViewBuilder private var accountRow: some View {
    if let account = cloud.account {
      NessaSettingsIdentityRow(
        account.shortName, detail: account.isNamed ? "Nessa account" : nil,
        mark: AccountMark.of(account), chosen: shown == .account, action: onAccount)
    } else {
      NessaSettingsIdentityRow(
        "Sign in to Nessa", detail: nil, mark: .symbol("person"),
        busy: cloud.phase == .signingIn
      ) { cloud.signIn(findingMacs: false) }
    }
  }

  /// Why nobody is signed in: the last step was not saved, the last try failed, or somebody signed this phone out from
  /// elsewhere.
  private var accountNote: String? {
    guard !cloud.signedIn else { return nil }
    if let problem = cloud.problem { return NessaCloudViewModel.sentence(problem) }
    if case .failed(let failure) = cloud.phase { return NessaCloudViewModel.sentence(failure) }
    return cloud.endedElsewhere ? NessaCloudViewModel.endedElsewhereSentence : nil
  }

  /// What the phone is connected to: the current Mac or the organization.
  private var devicesValue: String? {
    if let current = desktop.current { return current.name }
    if let signedIn = organization.organization { return signedIn.name }
    return nil
  }

  private var archivedValue: String? {
    let count = store.archivedConversations.count
    return count > 0 ? String(count) : nil
  }
}

/// The account's disc: the first letter of the name it goes by.
enum AccountMark {
  static func of(_ account: CloudAccount) -> NessaGraphiteDisc.Mark {
    guard account.isNamed, let letter = account.shortName.first else { return .symbol("person") }
    return .monogram(String(letter))
  }
}
