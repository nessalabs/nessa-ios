import NessaDesignSystem
import SwiftUI

/// What the home composer hands to the chat it starts, which shows it and sends it.
struct HomeFirstMessage: Equatable {
  let text: String
  let attachments: [DraftAttachment]
}

/// The screen the app opens on: a greeting and a composer. Sending starts a new chat with
/// that message; the sidebar holds every chat there already is.
struct NessaHomeView: View {
  var store: MessagesViewModel
  var gatewayEntry: GatewayEntryKey? = nil
  var desktop: DesktopLinkViewModel
  var organization: OrganizationSignInViewModel
  var dictation: DictationViewModel
  /// Hands back a first message whose chat couldn't be made.
  var outgoing: OutgoingMessagesViewModel
  let onMenu: () -> Void
  let onPair: () -> Void
  let onSignIn: () -> Void
  let onCompose: () -> Void
  /// Starts a chat with the composer's message; the caller opens it at once.
  let onStart: (HomeFirstMessage) -> Void
  @State private var draft = ""
  @State private var reply: MessageReply?
  @State private var attachments: [DraftAttachment] = []
  @State private var now = Date()

  var body: some View {
    VStack(spacing: MessagesStyle.greetingGap) {
      Spacer(minLength: 0)
      Text(HomeGreeting.text(at: now))
        .font(MessagesStyle.greeting).foregroundStyle(MessagesStyle.foreground)
        .multilineTextAlignment(.center)
        .accessibilityAddTraits(.isHeader)
      if needsPairing {
        // Nothing to talk to yet: pairing with the Mac is the way in.
        VStack(spacing: NessaSpacing.md) {
          Text("Connect your phone to your Mac or organization to start chatting.")
            .font(MessagesStyle.greetingDetail).foregroundStyle(MessagesStyle.secondary)
            .multilineTextAlignment(.center)
          Button(action: onPair) {
            Label("Connect your Mac", systemImage: "laptopcomputer")
              .frame(maxWidth: .infinity)
          }
          .buttonStyle(.nessaPrimary)
          if organization.available {
            Button(action: onSignIn) {
              Label("Sign in to your organization", systemImage: "building.2")
                .font(MessagesStyle.body)
                .foregroundStyle(MessagesStyle.secondary)
            }
            .buttonStyle(.nessaPress)
          }
        }
        .padding(NessaSpacing.lg)
        .nessaCard()
      }
      Spacer(minLength: 0)
    }
    .padding(.horizontal, MessagesStyle.horizontal)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .contentShape(Rectangle())
    .nessaTapDismissesKeyboard()
    // Back on home from a chat, no field here holds the keyboard: one left up by the chat
    // would float over the greeting with nothing to type into.
    .onAppear {
      NessaKeyboard.dismiss()
      takeReturned()
    }
    .onChange(of: outgoing.returned.isEmpty) { _, _ in takeReturned() }
    .messagesAmbientGround()
    .safeAreaInset(edge: .top, spacing: 0) { topBar }
    .messagesBar(edge: .bottom) {
      VStack(spacing: NessaSpacing.xs) {
        ConnectionStatusBanner(
          store: store, desktop: desktop.current, organization: organization.organization)
        if !needsPairing {
          MessageComposer(
            draft: $draft, reply: $reply, attachments: $attachments,
            recipient: recipient, dictation: dictation,
            sending: store.busy, connected: store.connected,
            attachmentPolicy: store.attachmentPolicy,
            submissionAllowed: canStart,
            placeholder: "Message \(recipient) or hold to talk",
            endsEditingOnSend: true,
            onSend: start)
        }
      }
      .padding(.bottom, MessagesStyle.bottomInset)
      // A dark ground under the bar keeps the composer clear of what scrolls behind it.
      .background {
        LinearGradient(
          stops: [
            .init(color: MessagesStyle.background, location: 0),
            .init(color: MessagesStyle.background.opacity(0.85), location: 0.55),
            .init(color: MessagesStyle.background.opacity(0), location: 1),
          ], startPoint: .bottom, endPoint: .top
        )
        .padding(.top, -MessagesStyle.footerRise)
        .ignoresSafeArea(edges: .bottom)
      }
    }
    #if os(iOS)
      .toolbar(.hidden, for: .navigationBar)
    #endif
    // The greeting follows the clock while the app stays open across an hour.
    .task {
      while !Task.isCancelled {
        try? await Task.sleep(for: .seconds(60))
        now = Date()
      }
    }
  }

  private var topBar: some View {
    HStack {
      Button(action: onMenu) {
        NessaIcon(.menu)
          .frame(width: MessagesStyle.homeButton, height: MessagesStyle.homeButton)
          // The whole disc takes the tap, not only the icon's thin strokes.
          .contentShape(Circle())
          .messagesGlass()
      }
      .buttonStyle(.nessaPress)
      .accessibilityLabel("Open sidebar")
      Spacer()
      Button(action: onCompose) {
        NessaIcon(.compose)
          .frame(width: MessagesStyle.homeButton, height: MessagesStyle.homeButton)
          // The whole disc takes the tap, not only the icon's thin strokes.
          .contentShape(Circle())
          .messagesGlass()
      }
      .buttonStyle(.nessaPress)
      .disabled(!canStart)
      .accessibilityLabel("New chat")
    }
    .foregroundStyle(MessagesStyle.foreground)
    .padding(.horizontal, NessaSpacing.md)
    .padding(.top, NessaSpacing.xs)
  }

  /// Who a new chat talks to: the gateway's one agent when it has one, else Nessa, which
  /// picks the agent itself.
  private var recipient: String {
    store.agentProfiles.count == 1 ? store.agentProfiles[0].displayName : "Nessa"
  }

  /// Not connected, not on the way back, and no Mac or organization to connect to.
  private var needsPairing: Bool {
    !store.connected && !store.reconnecting && desktop.current == nil
      && organization.organization == nil
  }

  /// The same conditions the gateway puts on making a chat.
  private var canStart: Bool { store.canCreateChat }

  /// A message whose chat couldn't be made comes back here, unless something new is typed.
  private func takeReturned() {
    guard draft.isEmpty, attachments.isEmpty,
      let first = outgoing.takeReturned(channel: nil, entry: gatewayEntry)
    else { return }
    draft = first.text
    attachments = first.attachments
  }

  /// The draft moves to the new chat, which opens at once and shows whether it got through.
  private func start() {
    let first = HomeFirstMessage(text: draft, attachments: attachments)
    draft = ""
    attachments = []
    onStart(first)
  }
}
