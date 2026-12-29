import NessaDesignSystem
import SwiftUI

/// Connect this phone to a Mac through the person's Nessa account: sign in, pick one of
/// their Macs, then approve the phone on that Mac. Signing in to an organization is the
/// other way in, offered beside it.
struct PairWithDesktopView: View {
  var store: DesktopLinkViewModel
  var cloud: NessaCloudViewModel
  var organization: OrganizationSignInViewModel
  /// A Mac already picked, in Settings' Devices: connecting to it starts at once.
  var chosen: CloudMac?
  /// Sign in to an organization instead; the caller closes this sheet first.
  let onOrganization: () -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    ScrollView {
      VStack(spacing: NessaSpacing.lg) {
        Group {
          switch store.phase {
          case .idle, .failed:
            CloudPairingSection(
              cloud: cloud, link: store,
              onOrganization: organization.available ? onOrganization : nil)
          case .finding, .choosing, .enrolling, .approving:
            // Pairing by code is gone from this phone; nothing starts these steps now.
            stage(icon: "laptopcomputer", title: "Connecting…", detail: nil)
          case .introducing(let gateway):
            stage(
              icon: "laptopcomputer",
              title: "Connecting to \(gateway.name)…",
              detail: "Reaching your Mac through your Nessa account.")
          case .confirming(let gateway, let fingerprint):
            confirming(gateway, fingerprint: fingerprint)
          case .linked(let desktop):
            linked(desktop)
          }
        }
        .transition(.opacity)
      }
      .animation(reduceMotion ? nil : PairingStyle.stepAnimation, value: phaseKey)
      .padding(.horizontal, MessagesStyle.horizontal)
      .padding(.vertical, NessaSpacing.md)
    }
    .defaultScrollAnchor(.center, for: .alignment)
    .defaultScrollAnchor(.top, for: .sizeChanges)
    .messagesScrollEdges()
    .messagesBar(edge: .top) { header }
    .foregroundStyle(MessagesStyle.foreground)
    .messagesAmbientGround()
    .onAppear {
      if let chosen {
        cloud.connect(chosen: chosen)
      } else if cloud.available {
        cloud.start()
      }
    }
    .onDisappear {
      if let target = store.activeTargetID, store.busy(for: target) {
        store.reset(for: target)
      }
      cloud.reset()
    }
    .sensoryFeedback(.success, trigger: phaseKey) { _, key in key == "linked" }
    .sensoryFeedback(.error, trigger: phaseKey) { _, key in key == "failed" }
  }

  private var phaseKey: String {
    switch store.phase {
    case .idle: return "idle"
    case .finding, .choosing, .enrolling, .approving: return "connecting"
    case .introducing: return "introducing"
    case .confirming: return "confirming"
    case .linked: return "linked"
    case .failed: return "failed"
    }
  }

  private var header: some View {
    HStack(spacing: NessaSpacing.sm) {
      Text("Connect your Mac").font(AgentDetailsStyle.title)
        .accessibilityAddTraits(.isHeader)
      Spacer(minLength: NessaSpacing.xs)
      Button { dismiss() } label: {
        Image(systemName: "xmark").font(MessagesStyle.icon)
          .frame(width: MessagesStyle.controlHeight, height: MessagesStyle.controlHeight)
          .messagesGlass()
      }
      .buttonStyle(.nessaPress)
      .accessibilityLabel("Close")
    }
    .frame(minHeight: MessagesStyle.controlHeight)
    .padding(.horizontal, MessagesStyle.horizontal)
    .padding(.top, NessaSpacing.sm)
  }

  private func stage(icon: String, title: String, detail: String?) -> some View {
    NessaConnectionStageCard(
      icon: icon, title: title, detail: detail, tone: .active, step: (current: 1, total: 3)
    ) {
      PairingSecondaryButton("Cancel") { cancelActivePairing() }
    }
  }

  /// The Mac took the introduction: its owner compares this phone's key
  /// fingerprint with the one the Mac shows, then allows it there.
  private func confirming(_ gateway: FoundGateway, fingerprint: String?) -> some View {
    NessaConnectionStageCard(
      icon: "checkmark.shield",
      title: "Approve on \(gateway.name)",
      detail: "On your Mac, click Allow to finish connecting this phone.",
      step: (current: 2, total: 3)
    ) {
      if let fingerprint {
        VStack(spacing: NessaSpacing.xxs) {
          Text("Check this matches on your Mac")
            .font(MessagesStyle.caption)
            .foregroundStyle(MessagesStyle.secondary)
          Text(fingerprint)
            .font(PairingStyle.fingerprintFont)
            .foregroundStyle(MessagesStyle.foreground)
            .speechSpellsOutCharacters()
            .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
      }
      PairingSecondaryButton("Cancel") { cancelActivePairing() }
    }
  }

  private func cancelActivePairing() {
    if let target = store.activeTargetID {
      store.reset(for: target)
    } else {
      store.reset()
    }
  }

  private func linked(_ desktop: LinkedDesktop) -> some View {
    NessaConnectionStageCard(
      icon: "checkmark",
      title: "Connected to \(desktop.name)",
      detail: "Chats and projects from your Mac appear here.",
      tone: .success
    ) {
      Button { dismiss() } label: {
        Text("Done").frame(maxWidth: .infinity)
      }
      .buttonStyle(.nessaPrimary)
    }
  }
}
