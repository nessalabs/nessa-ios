import NessaDesignSystem
import SwiftUI

/// The Nessa account this phone is signed in to: whose it is, the one list of the devices
/// signed in to it, removing one of them, and signing this phone out. None of that unpairs
/// a Mac.
struct AccountView: View {
  var cloud: NessaCloudViewModel
  /// Nobody is signed in on this phone any more: back to Settings.
  let onSignedOut: () -> Void
  @State private var signingOut = false
  @State private var confirming: CloudDevice?

  var body: some View {
    SettingsPage(title: "Account") {
      if let account = cloud.account {
        identity(account)
        if !cloud.devices.isEmpty {
          SettingsSection(header: "Signed in on") { devices }
        }
        CloudListingNote(cloud: cloud)
        NessaSettingsCard {
          NessaSettingsRow("Sign Out", role: .destructive, busy: signingOut) {
            signingOut = true
            Task {
              await cloud.signOut()
              signingOut = false
            }
          }
          .disabled(signingOut)
        }
        if let problem = cloud.problem {
          SettingsNote(NessaCloudViewModel.sentence(problem))
        }
      }
    }
    .task {
      cloud.clearProblem()
      await cloud.refresh()
    }
    // Signed out here, or found to be signed out from elsewhere while the page is open.
    .onChange(of: cloud.signedIn) { _, signedIn in if !signedIn { onSignedOut() } }
  }

  /// What removing `device` does, before the person agrees to it.
  static func removal(of device: CloudDevice) -> String {
    let signedOut = "\(device.name) will be signed out of your Nessa account."
    guard device.kind == .computer else { return signedOut }
    return signedOut
      + " Its webhook addresses stop for good. Its saved copies stay, and it stays paired with this phone if it was."
  }

  private func identity(_ account: CloudAccount) -> some View {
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
  }

  private var devices: some View {
    ForEach(Array(cloud.devices.enumerated()), id: \.element.id) { index, device in
      if index > 0 { NessaSettingsDivider() }
      NessaSettingsRow(
        device.name, symbol: DeviceStatus.symbol(device.kind),
        value: device.isThisPhone ? "This phone" : DeviceStatus.seen(device.seenAtMs),
        busy: cloud.removing.contains(device.id),
        action: device.isThisPhone ? nil : { confirming = device }
      )
      .question(
        about: device, asking: $confirming, title: "Remove \(device.name)?",
        message: Self.removal(of: device)
      ) {
        Button("Remove", role: .destructive) { Task { await cloud.remove(device) } }
        Button("Cancel", role: .cancel) {}
      }
    }
  }
}

/// The account's disc: the first letter of the name it goes by.
enum AccountMark {
  static func of(_ account: CloudAccount) -> NessaGraphiteDisc.Mark {
    guard account.isNamed, let letter = account.shortName.first else { return .symbol("person") }
    return .monogram(String(letter))
  }
}
