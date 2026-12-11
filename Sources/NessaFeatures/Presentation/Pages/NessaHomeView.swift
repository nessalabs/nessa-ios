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
  private enum PendingHomeAction {
    case start(HomeFirstMessage)
    case compose
  }

  var gateways: GatewaysViewModel
  var desktop: DesktopLinkViewModel
  var organization: OrganizationSignInViewModel
  var dictation: DictationViewModel
  /// Hands back a first message whose chat couldn't be made.
  var outgoing: OutgoingMessagesViewModel
  let onMenu: () -> Void
  let onPair: () -> Void
  let onSignIn: () -> Void
  let onCompose: (GatewaysViewModel.Destination) -> Void
  /// Starts a chat with the composer's message; the caller opens it at once.
  let onStart: (HomeFirstMessage, GatewaysViewModel.Destination) -> Void
  @State private var draft = ""
  @State private var reply: MessageReply?
  @State private var attachments: [DraftAttachment] = []
  @State private var now = Date()
  @State private var pickedComputer: GatewayID?
  @State private var pendingAction: PendingHomeAction?

  private var showsChooser: Bool { gateways.showsComputerSwitcher }

  private var selectedTarget: GatewayID? {
    guard showsChooser else { return nil }
    if let pickedComputer,
      gateways.computers.contains(where: { $0.gatewayID == pickedComputer })
    {
      return pickedComputer
    }
    return gateways.defaultNewChatGatewayID
  }

  private var selectedComputer: Computer? {
    guard let selectedTarget else { return nil }
    return gateways.computers.first { $0.gatewayID == selectedTarget }
  }

  private var targetDestination: GatewaysViewModel.Destination {
    showsChooser ? gateways.newChatDestination(for: selectedTarget) : gateways.currentDestination
  }

  private var store: MessagesViewModel { targetDestination.store }

  private var targetDesktop: LinkedDesktop? {
    if let entry = targetDestination.entry,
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
      takeReturned()
    }
    .onChange(of: outgoing.returned.isEmpty) { _, _ in takeReturned() }
    .onChange(of: targetDestination.entry) { _, _ in takeReturned() }
    .onChange(of: gateways.shownFilter) { _, _ in pickedComputer = nil }
    .confirmationDialog(
      "Choose a computer",
      isPresented: Binding(
        get: { pendingAction != nil },
        set: { if !$0 { pendingAction = nil } }
      ),
      titleVisibility: .visible
    ) {
      ForEach(gateways.computers) { computer in
        let status = ComputerDisplay.nonConnectedStatus(computer.status)
        let title = status.map { "\(computer.label) (\($0))" } ?? computer.label
        Button(title) {
          completePendingAction(on: computer.gatewayID)
        }
        .disabled(gateways.store(for: computer.gatewayID)?.canCreateChat != true)
      }
      Button("Cancel", role: .cancel) {
        if case .start(let first) = pendingAction, draft.isEmpty, attachments.isEmpty {
          draft = first.text
          attachments = first.attachments
        }
        pendingAction = nil
      }
    }
    .messagesAmbientGround()
    .safeAreaInset(edge: .top, spacing: 0) { topBar }
    .messagesBar(edge: .bottom) {
      VStack(spacing: NessaSpacing.xs) {
        ConnectionStatusBanner(
          store: store, desktop: targetDesktop, organization: organization.organization)
        if !needsPairing {
          if showsChooser {
            HStack(spacing: TasksStyle.chipSpacing) {
              ComputerChooserChip(
                computers: gateways.computers,
                selected: selectedComputer
              ) { chosen in
                pickedComputer = chosen.gatewayID
                gateways.setLastUsedComputer(chosen.gatewayID)
              }
              Spacer(minLength: 0)
            }
            .padding(.horizontal, MessagesStyle.horizontal)
          }
          MessageComposer(
            draft: $draft, reply: $reply, attachments: $attachments,
            recipient: recipient, dictation: dictation,
            sending: store.busy, connected: store.connected,
            attachmentPolicy: store.attachmentPolicy,
            submissionAllowed: canStart,
            placeholder: composerPlaceholder,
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
      Button(action: compose) {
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

  /// The same conditions the gateway puts on making a chat. When multiple computers exist
  /// with no unambiguous default yet, allow Send/Compose if any computer can create a chat.
  private var canStart: Bool {
    if showsChooser && selectedTarget == nil {
      return gateways.computers.contains { gateways.store(for: $0.gatewayID)?.canCreateChat == true }
    }
    return store.canCreateChat
  }

  /// A message whose chat couldn't be made comes back here, unless something new is typed.
  private func takeReturned() {
    guard draft.isEmpty, attachments.isEmpty,
      let first = outgoing.takeReturned(channel: nil, entry: targetDestination.entry)
    else { return }
    draft = first.text
    attachments = first.attachments
  }

  /// The draft moves to the new chat, which opens at once and shows whether it got through.
  private func start() {
    let first = HomeFirstMessage(text: draft, attachments: attachments)
    draft = ""
    attachments = []
    if showsChooser && selectedTarget == nil {
      pendingAction = .start(first)
      return
    }
    let destination = gateways.prepareNewChat(on: selectedTarget)
    onStart(first, destination)
  }

  private func compose() {
    if showsChooser && selectedTarget == nil {
      pendingAction = .compose
      return
    }
    let destination = gateways.prepareNewChat(on: selectedTarget)
    onCompose(destination)
  }

  private func completePendingAction(on gatewayID: GatewayID) {
    let action = pendingAction
    pendingAction = nil
    pickedComputer = gatewayID
    let destination = gateways.prepareNewChat(on: gatewayID)
    switch action {
    case .start(let first):
      onStart(first, destination)
    case .compose:
      onCompose(destination)
    case nil:
      break
    }
  }
}
