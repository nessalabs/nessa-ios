import NessaDesignSystem
import SwiftUI

/// The connection page, under Settings: the gateway's card and its action, then the paired
/// Mac, all on one spacing step.
struct NessaConnectionView: View {
  @ObservedObject var store: MessagesViewModel
  @Binding var address: String
  let instance: String
  @ObservedObject var desktop: DesktopLinkViewModel
  @ObservedObject var organization: OrganizationSignInViewModel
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
  /// A sign-out or a Mac being forgotten, which the other card's button waits out.
  @State private var forgetting = false
  @State private var draftAddress = ""
  @State private var credential = ""
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: NessaSpacing.lg) {
        if store.connected {
          statusCard(connected: true)
          Button { Task { await store.manualDisconnect() } } label: {
            Text("Disconnect").foregroundStyle(MessagesStyle.danger)
              .frame(maxWidth: .infinity, minHeight: MessagesStyle.controlHeight)
              .background(MessagesStyle.control, in: Capsule())
          }
          .font(MessagesStyle.title).buttonStyle(.nessaPress)
        } else if store.hasSavedConnection {
          statusCard(connected: false)
          Button(action: onConnect) {
            Text(store.busy ? "Connecting…" : "Connect").frame(maxWidth: .infinity)
          }
          .buttonStyle(.nessaPrimary).disabled(store.busy || store.phoneSetupBusy || !canConnect)
          errorText
        } else {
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
        if desktop.available { desktopCard }
        if organization.available { organizationCard }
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
    .onAppear { draftAddress = store.currentGatewayAddress ?? address }
  }

  private var endpoint: String {
    if store.connected { return store.currentGatewayAddress ?? address }
    return store.savedReconnectGatewayAddress ?? "Saved gateway unavailable"
  }

  /// The status and the gateway as two rows of one card, their labels on one leading edge.
  private func statusCard(connected: Bool) -> some View {
    VStack(spacing: 0) {
      HStack(spacing: NessaSpacing.xs) {
        Text("Status").foregroundStyle(MessagesStyle.secondary)
        Spacer(minLength: NessaSpacing.md)
        Circle().fill(connected ? NessaColor.accent : NessaColor.mutedForeground)
          .frame(width: MessagesStyle.statusDot, height: MessagesStyle.statusDot)
        Text(connected ? "Connected" : "Disconnected")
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
          forgetting = true
          Task {
            // The session lets go of the organization first, then its sign-in is forgotten.
            await store.forget(.organization(signedIn)) { await organization.signOut() }
            forgetting = false
            onRouteChanged()
          }
        } label: {
          Text("Sign out").foregroundStyle(MessagesStyle.danger)
            .modifier(ConnectionRow())
        }
        .buttonStyle(.nessaPress).disabled(forgetting)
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
          forgetting = true
          Task {
            // The session lets go of the Mac first, then the Mac is forgotten.
            await store.forget(.desktop(linked)) { await desktop.unlink() }
            forgetting = false
            onRouteChanged()
          }
        } label: {
          Text("Forget this Mac").foregroundStyle(MessagesStyle.danger)
            .modifier(ConnectionRow())
        }
        .buttonStyle(.nessaPress).disabled(forgetting)
      }
      .font(MessagesStyle.body).nessaCard()
    } else {
      Button(action: onPair) {
        Label("Pair with your Mac", systemImage: "qrcode.viewfinder")
          .foregroundStyle(MessagesStyle.foreground)
          .frame(maxWidth: .infinity, minHeight: MessagesStyle.controlHeight)
          .background(MessagesStyle.control, in: Capsule())
      }
      .font(MessagesStyle.title).buttonStyle(.nessaPress)
    }
  }

  private var divider: some View {
    Rectangle().fill(NessaColor.hairline).frame(height: MessagesStyle.rowDivider)
      .padding(.leading, NessaSpacing.md)
  }

  @ViewBuilder private var errorText: some View {
    if let error = store.error ?? store.phoneSyncError {
      Text(error).font(MessagesStyle.caption).foregroundStyle(MessagesStyle.secondary)
        .padding(.horizontal, NessaSpacing.md)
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
