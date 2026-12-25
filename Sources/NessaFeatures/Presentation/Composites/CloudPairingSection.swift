import NessaDesignSystem
import SwiftUI

/// Pairing through the person's Nessa account, before a Mac is being
/// connected: the sign-in button, the Macs the account lists, or why that
/// stopped. The connecting and approval steps are the pairing sheet's own.
struct CloudPairingSection: View {
  var cloud: NessaCloudViewModel
  var link: DesktopLinkViewModel
  /// Sign in to an organization instead, when this build can.
  let onOrganization: (() -> Void)?

  var body: some View {
    VStack(spacing: NessaSpacing.md) {
      if case .failed(let failure) = link.phase {
        PairingFailureCard(
          message: DesktopLinkViewModel.sentence(failure),
          action: failure == .signedOut ? "Sign in again" : "Try again"
        ) { cloud.recover(from: failure) }
      } else {
        content
      }
    }
  }

  @ViewBuilder private var content: some View {
    switch cloud.phase {
    case .signedOut:
      signInCard
    case .signingIn:
      NessaConnectionStageCard(
        icon: "person.crop.circle",
        title: "Signing in…",
        detail: "Finish signing in to Nessa in the window that opened.",
        step: (current: 0, total: 3)
      ) { EmptyView() }
    case .findingMacs:
      NessaConnectionStageCard(
        icon: "desktopcomputer",
        title: "Finding your Macs…",
        detail: cloud.account.flatMap { $0.isNamed ? "Signed in as \($0.displayName)." : nil },
        step: (current: 0, total: 3)
      ) { EmptyView() }
    case .macs(let macs) where macs.isEmpty:
      NessaConnectionStageCard(
        icon: "desktopcomputer",
        title: cloud.unreadyComputers.isEmpty ? "No Macs yet" : "Your Mac isn't ready yet",
        detail: cloud.unreadyComputers.isEmpty
          ? "Sign in to Nessa on your Mac with the same account, then try again."
          : "It is signed in, but this phone can't reach it yet. Open Nessa on your Mac, then try again.",
        tone: .neutral
      ) {
        Button { cloud.findMacs() } label: {
          Text("Try again").frame(maxWidth: .infinity)
        }
        .buttonStyle(.nessaPrimary)
      }
    case .macs(let macs):
      macList(macs)
    case .failed(let failure):
      PairingFailureCard(
        message: NessaCloudViewModel.sentence(failure),
        action: cloud.signsInAgain(after: failure) ? "Sign in again" : "Try again"
      ) { cloud.retry(after: failure) }
    }
  }

  @ViewBuilder private var signInCard: some View {
    if !cloud.available {
      // No Nessa account in this build: the organization is the only way in.
      organizationButton
    } else {
      nessaSignInCard
    }
  }

  @ViewBuilder private var organizationButton: some View {
    if let onOrganization {
      Button(action: onOrganization) {
        Label("Sign in to your organization", systemImage: "building.2")
          .font(MessagesStyle.body)
          .foregroundStyle(MessagesStyle.secondary)
          .padding(.vertical, NessaSpacing.xs)
      }
      .buttonStyle(.nessaPress)
    }
  }

  private var nessaSignInCard: some View {
    NessaConnectionStageCard(
      icon: "person.crop.circle.badge.checkmark",
      title: "Connect with your Nessa account",
      detail: cloud.endedElsewhere
        ? NessaCloudViewModel.endedElsewhereSentence
        : "Sign in with the same account you use on your Mac. Your Mac asks you to approve this phone the first time.",
      tone: .neutral
    ) {
      Button { cloud.signIn() } label: {
        Text("Sign in with Nessa").frame(maxWidth: .infinity)
      }
      .buttonStyle(.nessaPrimary)
      .accessibilityHint("Opens Nessa sign-in")
      organizationButton
    }
  }

  private func macList(_ macs: [CloudMac]) -> some View {
    VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
        Text("Your Macs").font(MessagesStyle.title)
          .accessibilityAddTraits(.isHeader)
        Text("Choose the Mac to connect to.")
          .font(MessagesStyle.caption)
          .foregroundStyle(MessagesStyle.secondary)
      }
      PairingChoiceList(choices: macs.map(Self.choice)) { choice in
        if let mac = macs.first(where: { $0.id == choice.id }) { cloud.connect(mac) }
      }
    }
  }

  static func choice(_ mac: CloudMac) -> PairingChoice {
    PairingChoice(id: mac.id, title: mac.name, detail: DeviceStatus.seen(mac.seenAtMs))
  }
}
