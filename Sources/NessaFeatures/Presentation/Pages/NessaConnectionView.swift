import NessaDesignSystem
import SwiftUI

/// The connection page, under Settings: current session status, paired Mac,
/// organization sign-in, and an optional manual gateway disclosure for direct
/// WebSocket connections.
struct NessaConnectionView: View {
  var store: MessagesViewModel
  @Binding var address: String
  let instance: String
  var desktop: DesktopLinkViewModel
  var organization: OrganizationSignInViewModel
  /// Open pairing with a Mac by its code.
  let onPair: () -> Void
  /// Open signing in to an organization.
  let onSignIn: () -> Void
  /// Open the chats the linked Mac shares.
  let onShowChats: () -> Void
  /// Move the session to the way in the phone now keeps, after a record went.
  let onRouteChanged: () -> Void
  /// Connect the way in the phone keeps, as the person asked.
  let onConnect: () -> Void
  /// The phone has read what it keeps, so Connect knows which way to take.
  let canConnect: Bool
  @State private var draftAddress = ""
  @State private var credential = ""
  @State private var showManualGateway = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var summary: ConnectionStatusSummary {
    ConnectionStatusSummary.resolve(
      store: store, desktop: desktop.linked, organization: organization.organization)
  }

  private var hasGuidedOptions: Bool {
    desktop.available || organization.available
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: NessaSpacing.lg) {
        if store.connected {
          statusCard
          Button { Task { await store.manualDisconnect() } } label: {
            Text("Disconnect").foregroundStyle(MessagesStyle.danger)
              .frame(maxWidth: .infinity, minHeight: MessagesStyle.controlHeight)
              .background(MessagesStyle.control, in: Capsule())
          }
          .font(MessagesStyle.title).buttonStyle(.nessaPress)
        } else if store.reconnectTarget != nil {
          statusCard
          Button(action: onConnect) {
            Text(store.busy || store.reconnecting ? "Connecting…" : "Connect")
              .frame(maxWidth: .infinity)
          }
          .buttonStyle(.nessaPrimary)
          .disabled(store.busy || store.phoneSetupBusy || !canConnect)
          errorText
        }

        if desktop.available { desktopCard }
        if organization.available { organizationCard }

        if !store.connected && store.reconnectTarget == nil {
          manualGatewaySection
        }
      }
      .padding(.horizontal, MessagesStyle.horizontal)
      .padding(.top, NessaSpacing.xs)
      .padding(.bottom, NessaSpacing.xl)
    }
    .scrollDismissesKeyboard(.interactively)
    .messagesScrollEdges()
    .foregroundStyle(MessagesStyle.foreground)
    .messagesAmbientGround()
    .navigationTitle("Connection")
    .nessaInlineNavigationTitle()
    .toolbar { BarTitle("Connection") }
    .onAppear {
      draftAddress = store.currentGatewayAddress ?? address
      if !hasGuidedOptions { showManualGateway = true }
    }
  }

  private var endpoint: String {
    if store.connected { return store.currentGatewayAddress ?? address }
    return store.reconnectAddress ?? "Saved gateway unavailable"
  }

  /// The status and the gateway as rows of one card, their labels on one leading edge.
  private var statusCard: some View {
    VStack(spacing: 0) {
      HStack(spacing: NessaSpacing.xs) {
        Text("Status").foregroundStyle(MessagesStyle.secondary)
        Spacer(minLength: NessaSpacing.md)
        NessaStatusBadge(state: summary.state, label: summary.label)
      }
      .modifier(ConnectionRow())
      .accessibilityElement(children: .combine)
      divider
      VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
        Text("Gateway").font(MessagesStyle.caption).foregroundStyle(MessagesStyle.secondary)
        Text(endpoint).font(NessaType.mono).textSelection(.enabled)
          .fixedSize(horizontal: false, vertical: true)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.vertical, NessaSpacing.sm)
      .padding(.horizontal, NessaSpacing.md)
    }
    .font(MessagesStyle.body).nessaCard()
  }

  /// Direct WebSocket + credential connection, tucked behind a toggle when
  /// Mac pairing or organization sign-in is available.
  @ViewBuilder private var manualGatewaySection: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      if hasGuidedOptions {
        Button {
          withAnimation(reduceMotion ? nil : NessaMotion.standard()) {
            showManualGateway.toggle()
          }
        } label: {
          HStack(spacing: NessaSpacing.xs) {
            Text("Manual gateway")
              .font(MessagesStyle.caption.weight(.medium))
              .foregroundStyle(MessagesStyle.secondary)
            Spacer()
            Image(systemName: showManualGateway ? "chevron.up" : "chevron.down")
              .font(MessagesStyle.smallIcon)
              .foregroundStyle(MessagesStyle.separator)
          }
          .padding(.horizontal, NessaSpacing.xs)
          .contentShape(Rectangle())
        }
        .buttonStyle(.nessaPress)
      }

      if showManualGateway || !hasGuidedOptions {
        VStack(spacing: 0) {
          TextField("wss://your-host/session", text: $draftAddress).nessaCredentialInput()
            .modifier(ConnectionRow())
          divider
          SecureField("Credential", text: $credential).nessaCredentialInput()
            .modifier(ConnectionRow())
        }
        .font(MessagesStyle.body).nessaCard()

        Button {
          let selectedAddress = draftAddress
          let selectedCredential = credential
          Task {
            await store.connect(
              address: selectedAddress, credential: selectedCredential, instance: instance)
            if store.connected { address = selectedAddress }
          }
        } label: {
          Text(store.busy ? "Connecting…" : "Connect").frame(maxWidth: .infinity)
        }
        .buttonStyle(.nessaPrimary).disabled(store.busy || credential.isEmpty)
        errorText
      }
    }
  }

  /// The organization this phone signed in to, or the way to sign in to one.
  @ViewBuilder private var organizationCard: some View {
    if let signedIn = organization.organization {
      VStack(spacing: 0) {
        HStack(spacing: NessaSpacing.xs) {
          Text("Organization").foregroundStyle(MessagesStyle.secondary)
          Spacer(minLength: NessaSpacing.md)
          Text(signedIn.name).lineLimit(1).truncationMode(.middle)
        }
        .modifier(ConnectionRow())
        .accessibilityElement(children: .combine)
        divider
        Button {
          Task {
            // The session lets go of the organization first, then its sign-in is forgotten.
            await store.forget(.organization(signedIn)) { await organization.signOut() }
            onRouteChanged()
          }
        } label: {
          Text("Sign out").foregroundStyle(MessagesStyle.danger)
            .modifier(ConnectionRow())
        }
        .buttonStyle(.nessaPress).disabled(store.forgetting)
      }
      .font(MessagesStyle.body).nessaCard()
    } else {
      Button(action: onSignIn) {
        Label("Sign in to your organization", systemImage: "building.2")
          .foregroundStyle(MessagesStyle.foreground)
          .frame(maxWidth: .infinity, minHeight: MessagesStyle.controlHeight)
          .background(MessagesStyle.control, in: Capsule())
      }
      .font(MessagesStyle.title).buttonStyle(.nessaPress)
    }
  }

  /// The Mac this phone paired with by its code, or the way to pair one.
  @ViewBuilder private var desktopCard: some View {
    if let linked = desktop.linked {
      VStack(spacing: 0) {
        HStack(spacing: NessaSpacing.xs) {
          Text("Mac").foregroundStyle(MessagesStyle.secondary)
          Spacer(minLength: NessaSpacing.md)
          Text(linked.name).lineLimit(1)
        }
        .modifier(ConnectionRow())
        divider
        Button(action: onShowChats) {
          HStack {
            Text("Shared chats")
            Spacer()
            Image(systemName: "chevron.right").font(MessagesStyle.smallIcon)
              .foregroundStyle(MessagesStyle.separator)
          }
          .modifier(ConnectionRow())
        }
        .buttonStyle(.nessaPress)
        divider
        Button {
          Task {
            // The session lets go of the Mac first, then the Mac is forgotten.
            await store.forget(.desktop(linked)) { await desktop.unlink() }
            onRouteChanged()
          }
        } label: {
          Text("Forget this Mac").foregroundStyle(MessagesStyle.danger)
            .modifier(ConnectionRow())
        }
        .buttonStyle(.nessaPress).disabled(store.forgetting)
      }
      .font(MessagesStyle.body).nessaCard()
    } else {
      Button(action: onPair) {
        Label("Pair with your Mac", systemImage: "qrcode.viewfinder")
          .frame(maxWidth: .infinity)
      }
      .buttonStyle(.nessaPrimary)
    }
  }

  private var divider: some View {
    Rectangle().fill(NessaColor.hairline).frame(height: MessagesStyle.rowDivider)
      .padding(.leading, NessaSpacing.md)
  }

  @ViewBuilder private var errorText: some View {
    if let error = store.error ?? store.phoneSyncError {
      Text(error)
        .font(MessagesStyle.caption)
        .foregroundStyle(MessagesStyle.danger)
        .padding(.horizontal, NessaSpacing.xs)
    }
  }
}

/// One row of a connection card: a control's height, the card's inner inset.
private struct ConnectionRow: ViewModifier {
  func body(content: Content) -> some View {
    content.padding(.horizontal, NessaSpacing.md)
      .frame(maxWidth: .infinity, minHeight: MessagesStyle.controlHeight, alignment: .leading)
  }
}
