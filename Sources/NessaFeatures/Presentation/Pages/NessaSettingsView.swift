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
  let onArchived: () -> Void
  let onAbout: () -> Void

  private var summary: ConnectionStatusSummary {
    ConnectionStatusSummary.resolve(
      store: store, desktop: desktop.current, organization: organization.organization)
  }

  var body: some View {
    SettingsPage(title: "Settings") {
      if cloud.accountAvailable {
        NessaSettingsCard { accountRow }
      }
      if let signedIn = organization.organization {
        NessaSettingsCard {
          NessaSettingsIdentityRow(
            signedIn.name, detail: "Organization account", mark: .symbol("building.2"),
            action: onOrganization)
        }
      }
      NessaSettingsCard {
        NessaSettingsRow(
          "Devices", symbol: "laptopcomputer.and.iphone", value: devicesValue,
          presence: devicesValue == nil ? nil : summary.state, action: onDevices)
        NessaSettingsDivider()
        NessaSettingsRow(
          "Archived chats", symbol: "archivebox", value: archivedValue, action: onArchived)
      }
      NessaSettingsCard {
        NessaSettingsRow("About", symbol: "info.circle", action: onAbout)
      }
    }
    .task(id: store.connected) { if store.connected { await store.loadArchived() } }
  }

  /// Signed in: the account's page. Signed out: signing in, without pairing a Mac.
  @ViewBuilder private var accountRow: some View {
    if let account = cloud.account {
      NessaSettingsIdentityRow(
        account.shortName,
        detail: account.expired ? "Nessa account · sign-in ended" : "Nessa account",
        mark: AccountMark.of(account), action: onAccount)
    } else {
      NessaSettingsIdentityRow(
        "Sign in to Nessa", detail: signInDetail, mark: .symbol("person"),
        busy: cloud.phase == .signingIn
      ) { cloud.signIn(findingMacs: false) }
    }
  }

  private var signInDetail: String? {
    if case .failed(let failure) = cloud.phase { return NessaCloudViewModel.sentence(failure) }
    return nil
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
    let letter = account.shortName.first.map(String.init) ?? "N"
    return account.shortName == "Nessa account" ? .symbol("person") : .monogram(letter)
  }
}
