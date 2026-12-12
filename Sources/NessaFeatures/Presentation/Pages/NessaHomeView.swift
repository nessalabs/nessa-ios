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
  var gateways: GatewaysViewModel
  /// The draft and which computer a new chat goes to; shared with the sidebar's New chat.
  @Bindable var composer: HomeComposerModel
  var desktop: DesktopLinkViewModel
  var organization: OrganizationSignInViewModel
  var dictation: DictationViewModel
  let onMenu: () -> Void
  let onPair: () -> Void
  let onSignIn: () -> Void
  let onCompose: (GatewaysViewModel.Destination) -> Void
  /// Opens a chat Home started with the composer's message; `true` when the keyboard was up
  /// as it was sent, so the chat's composer takes it over without it going down.
  let onOpenChat: (GatewayItemID, Bool) -> Void
  @State private var reply: MessageReply?
  /// The composer holds the keyboard.
  @State private var keyboardUp = false
  @State private var now = Date()

  private var showsChooser: Bool { gateways.showsComputerSwitcher }

  private var selectedComputer: Computer? {
    guard let selectedTarget = composer.selectedTarget else { return nil }
    return gateways.computers.first { $0.gatewayID == selectedTarget }
  }

  /// The chosen computer's store, or the current Mac's while none is chosen; only for what the
  /// composer shows, never for where a chat goes.
  private var store: MessagesViewModel {
    (composer.destination ?? gateways.currentDestination).store
  }

  private var targetDesktop: LinkedDesktop? {
    if let entry = composer.destination?.entry,
      let matched = desktop.linkedDesktops.first(where: { $0.id == entry.rawValue })
    {
      return matched
    }
    return desktop.current
  }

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
      composer.restoreReturned()
    }
    .onChange(of: composer.outgoing.returned.count) { _, _ in composer.restoreReturned() }
    .onChange(of: composer.destination?.entry) { _, _ in composer.restoreReturned() }
    .onChange(of: gateways.computers) { _, _ in composer.restoreReturned() }
    .onChange(of: gateways.shownFilter) { _, _ in composer.picked = nil }
    // The request rides in `presenting`, so a button still has it if the dialog clears
    // `pending` as it closes; the draft stays in the composer until a computer is chosen.
    .confirmationDialog(
      "Choose a computer",
      isPresented: Binding(
        get: { composer.pending != nil },
        set: { if !$0 { composer.cancel() } }
      ),
      titleVisibility: .visible,
      presenting: composer.pending
    ) { request in
      ForEach(gateways.computers) { computer in
        let status = ComputerDisplay.nonConnectedStatus(computer.status)
        let title = status.map { "\(computer.label) (\($0))" } ?? computer.label
        Button(title) {
          open(composer.choose(computer.gatewayID, for: request))
        }
        .disabled(gateways.store(for: computer.gatewayID)?.canCreateChat != true)
      }
      Button("Cancel", role: .cancel) { composer.cancel() }
    }
    .messagesAmbientGround()
    .safeAreaInset(edge: .top, spacing: 0) { topBar }
    .messagesBar(edge: .bottom) {
      VStack(spacing: NessaSpacing.xs) {
        if let reason = composer.blockedReason {
          MessagesStatusPill(reason, working: false)
        } else if composer.destination != nil || !showsChooser {
          ConnectionStatusBanner(
            store: store, desktop: targetDesktop, organization: organization.organization)
        }
        if !needsPairing {
          if showsChooser {
            HStack(spacing: TasksStyle.chipSpacing) {
              ComputerChooserChip(
                computers: gateways.computers,
                selected: selectedComputer
              ) { chosen in
                composer.picked = chosen.gatewayID
              }
              Spacer(minLength: 0)
            }
            .padding(.horizontal, MessagesStyle.horizontal)
          }
          MessageComposer(
            draft: $composer.draft, reply: $reply, attachments: $composer.attachments,
            recipient: recipient, dictation: dictation,
            sending: store.busy, connected: connected,
            attachmentPolicy: store.attachmentPolicy,
            submissionAllowed: canStart,
            placeholder: composerPlaceholder,
            // A keyboard that is up stays up: the chat this send opens in Home's place takes it
            // over, so the composer doesn't drop and rise again. One that is down stays down.
            endsEditingOnSend: !keyboardUp,
            keyboardUp: $keyboardUp,
            onSend: { open(composer.send(), keyboardUp: keyboardUp) })
        }
      }
      // No inset of its own: the composer keeps its own, as in a chat, so it rests exactly where
      // the chat's composer does and doesn't jump as Home turns into the chat it starts.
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
    // Hidden, but named: a screen opened from Home lists it by name in the back button's
    // long-press history menu. The editor role keeps that back button a bare chevron, as it
    // was before Home had a title.
    .navigationTitle(NessaScreenTitle.home)
    #if os(iOS)
      .toolbar(.hidden, for: .navigationBar)
      .toolbarRole(.editor)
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
      Button(action: { open(composer.compose()) }) {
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

  private var composerPlaceholder: String {
    if showsChooser, let selectedComputer {
      return "Message \(recipient) on \(selectedComputer.label)"
    }
    return "Message \(recipient) or hold to talk"
  }

  /// Not connected, not on the way back, and no Mac or organization to connect to.
  private var needsPairing: Bool {
    !store.connected && !store.reconnecting && desktop.current == nil
      && organization.organization == nil
  }

  /// The composer's link: the chosen computer's, and down while a chosen computer isn't live.
  private var connected: Bool {
    if case .unavailable = composer.resolution { return false }
    return store.connected
  }

  /// The same conditions the gateway puts on making a chat, on the chosen computer, or on any
  /// computer while one is still to be chosen.
  private var canStart: Bool { composer.canStart }

  private func open(_ opened: HomeComposerModel.Opened?, keyboardUp: Bool = false) {
    switch opened {
    case .chat(let id): onOpenChat(id, keyboardUp)
    case .compose(let destination): onCompose(destination)
    case nil: break
    }
  }
}
