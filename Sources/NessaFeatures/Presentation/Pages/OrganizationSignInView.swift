import NessaDesignSystem
import SwiftUI

/// Sign this phone in to an organization's hosted gateway: type its address,
/// then sign in with the company's identity provider in the system's sheet.
struct OrganizationSignInView: View {
  var store: OrganizationSignInViewModel
  @State private var typed = ""
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    ScrollView {
      VStack(spacing: NessaSpacing.lg) {
        Group {
          switch store.phase {
          case .idle, .failed: form
          case .signingIn: signingIn
          case .signedIn(let organization): signedIn(organization)
          }
        }
        .transition(.opacity)
      }
      .animation(reduceMotion ? nil : PairingStyle.stepAnimation, value: store.phase)
      .padding(.horizontal, MessagesStyle.horizontal)
      .padding(.vertical, NessaSpacing.md)
    }
    .defaultScrollAnchor(.center, for: .alignment)
    .defaultScrollAnchor(.top, for: .sizeChanges)
    .scrollDismissesKeyboard(.interactively)
    .messagesScrollEdges()
    .messagesBar(edge: .top) { header }
    .foregroundStyle(MessagesStyle.foreground)
    .messagesAmbientGround()
    .onDisappear { if store.busy { store.reset() } }
    .sensoryFeedback(.success, trigger: store.phase) { _, phase in
      if case .signedIn = phase { return true }
      return false
    }
  }

  private var header: some View {
    HStack(spacing: NessaSpacing.sm) {
      Text("Sign in to your organization").font(AgentDetailsStyle.title)
        .accessibilityAddTraits(.isHeader)
      Spacer(minLength: NessaSpacing.xs)
      Button { dismiss() } label: {
        Image(systemName: "xmark").font(MessagesStyle.icon)
          .frame(width: MessagesStyle.controlHeight, height: MessagesStyle.controlHeight)
          .messagesGlass()
      }
      .buttonStyle(.nessaPress)
      .accessibilityLabel("Close sign-in")
    }
    .frame(minHeight: MessagesStyle.controlHeight)
    .padding(.horizontal, MessagesStyle.horizontal)
    .padding(.top, NessaSpacing.sm)
  }

  private var form: some View {
    VStack(spacing: NessaSpacing.md) {
      Text("Type your organization’s Nessa address")
        .font(MessagesStyle.body).foregroundStyle(MessagesStyle.secondary)
        .multilineTextAlignment(.center)
      VStack(spacing: 0) {
        TextField("nessa.example.com", text: $typed)
          .font(MessagesStyle.body).multilineTextAlignment(.center)
          .autocorrectionDisabled()
          #if os(iOS)
            .textContentType(.URL)
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
          #endif
          .frame(maxWidth: .infinity, minHeight: MessagesStyle.controlHeight)
          .onSubmit(submit)
      }
      .nessaCard()
      if case .failed(let sentence) = store.phase {
        Text(sentence).font(MessagesStyle.caption).foregroundStyle(MessagesStyle.danger)
          .multilineTextAlignment(.center)
      }
      Button(action: submit) {
        Text("Sign in").frame(maxWidth: .infinity)
      }
      .buttonStyle(.nessaPrimary).disabled(address.isEmpty)
    }
  }

  private var signingIn: some View {
    NessaConnectionStageCard(
      icon: "building.2",
      title: "Signing in…",
      detail: "Finish signing in with your company account in the sheet.",
      tone: .active
    ) {
      Button("Cancel") { store.reset() }
        .font(MessagesStyle.body)
        .foregroundStyle(MessagesStyle.secondary)
        .buttonStyle(.nessaPress)
    }
  }

  private func signedIn(_ organization: HostedOrganization) -> some View {
    NessaConnectionStageCard(
      icon: "checkmark",
      title: "Signed in to \(organization.name)",
      detail: "Your organization’s chats and projects appear here.",
      tone: .success
    ) {
      Button { dismiss() } label: { Text("Done").frame(maxWidth: .infinity) }
        .buttonStyle(.nessaPrimary)
    }
  }

  private var address: String { typed.trimmingCharacters(in: .whitespacesAndNewlines) }

  private func submit() {
    guard !address.isEmpty else { return }
    store.submit(address)
  }
}
