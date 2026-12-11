import NessaDesignSystem
import SwiftUI

/// The Nessa account this phone is signed in to, and signing out of it. Signing out keeps
/// the paired Mac paired.
struct AccountView: View {
  var cloud: NessaCloudViewModel
  /// The account is gone from this phone: back to Settings.
  let onSignedOut: () -> Void
  @State private var signingOut = false

  var body: some View {
    SettingsPage(title: "Account", showsTitle: false) {
      if let account = cloud.account {
        VStack(spacing: SettingsStyle.profileGap) {
          NessaGraphiteDisc(AccountMark.of(account), size: SettingsStyle.profileDisc, lifted: true)
          Text(account.shortName)
            .font(SettingsStyle.profileName)
            .tracking(SettingsStyle.rowTitleTracking)
            .lineLimit(1)
          if let email = account.email, !email.isEmpty {
            Text(email)
              .font(SettingsStyle.profileDetail)
              .foregroundStyle(SettingsStyle.valueInk)
              .lineLimit(1)
              .truncationMode(.middle)
          }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, NessaSpacing.lg)
        .padding(.bottom, SettingsStyle.profileBottom - SettingsStyle.groupGap)
        .accessibilityElement(children: .combine)

        if account.expired {
          NessaSettingsCard { NessaSettingsRow("Sign-in", value: "Ended") }
        }
        NessaSettingsCard {
          NessaSettingsRow("Sign Out", role: .destructive, busy: signingOut) {
            signingOut = true
            Task {
              await cloud.signOut()
              signingOut = false
              if cloud.account == nil { onSignedOut() }
            }
          }
          .disabled(signingOut)
        }
      }
    }
  }
}
