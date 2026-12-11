import NessaDesignSystem
import SwiftUI

/// The organization this phone is signed in to: its address, whether the session is on it,
/// and signing out of it.
struct OrganizationDetailView: View {
  var store: MessagesViewModel
  var organization: OrganizationSignInViewModel
  /// The session moves to the way in the phone now keeps, after the sign-in went.
  let onRouteChanged: () -> Void
  /// The organization is gone from this phone: back to Settings.
  let onSignedOut: () -> Void

  var body: some View {
    SettingsPage(title: organization.organization?.name ?? "Organization") {
      if let signedIn = organization.organization {
        let status = OrganizationStatus.of(signedIn, store: store)
        NessaSettingsCard {
          NessaSettingsRow("Status", value: status.label, presence: status.state)
          NessaSettingsDivider(inset: SettingsStyle.plainDividerInset)
          NessaSettingsRow("Address", value: signedIn.name)
        }
        NessaSettingsCard {
          NessaSettingsRow(
            "Sign Out of Organization", role: .destructive, busy: store.forgetting
          ) {
            Task {
              // The session lets go of the organization first, then its sign-in is forgotten.
              await store.forget(.organization(signedIn)) { await organization.signOut() }
              onRouteChanged()
              if organization.organization == nil { onSignedOut() }
            }
          }
          .disabled(store.forgetting)
        }
      }
    }
  }
}

/// Whether the session is on one organization, in the words a status row uses.
enum OrganizationStatus {
  @MainActor
  static func of(_ signedIn: HostedOrganization, store: MessagesViewModel)
    -> (state: NessaStatusBadge.State, label: String)
  {
    guard store.hostedOrigin == signedIn.origin else { return (.disconnected, "Not in use") }
    let summary = ConnectionStatusSummary.resolve(store: store, organization: signedIn)
    return (summary.state, DeviceStatus.label(summary))
  }
}
