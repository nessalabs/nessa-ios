import NessaDesignSystem
import SwiftUI

/// What the home composer hands to the chat it starts, which shows it and sends it.
struct HomeFirstMessage: Equatable {
  let text: String
  let attachments: [DraftAttachment]
}

/// Top-level persistent bottom tabs for the app shell.
enum NessaHomeTab: Hashable {
  case chat, projects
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
  @Binding var tab: NessaHomeTab
  /// Shows the sidebar; nil while it stands beside Home.
  let onMenu: (() -> Void)?
  let onPair: () -> Void
  let onSignIn: () -> Void
  let onCompose: (GatewaysViewModel.Destination) -> Void
  /// Opens a chat Home started with the composer's message; `true` when the keyboard was up
  /// as it was sent, so the chat's composer takes it over without it going down.
  let onOpenChat: (GatewayItemID, Bool) -> Void
  /// Opens a project chosen from Home's Projects tab.
  let onOpenProject: (GatewayItem<NessaChannel>) -> Void
  @Environment(\.workColumn) private var column
  @State private var searchingProjects = false
  @State private var projectQuery = ""
  @State private var reply: MessageReply?
  /// The composer holds the keyboard.
  @State private var keyboardUp = false
  @State private var now = Date()
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
    ZStack {
      chatContent
        // Over the greeting, which stays where it is. Drawn from the bar below, the pill stood
        // outside it, where no tap arrives.
        .overlay(alignment: .bottom) {
          if !needsPairing, composer.blockedReason == nil,
            composer.destination != nil || !showsChooser
          {
            ConnectionStatusBanner(
              store: store, desktop: targetDesktop, organization: organization.organization
            )
            .padding(.bottom, NessaSpacing.xs)
          }
        }
        .opacity(tab == .chat ? 1 : 0)
        .allowsHitTesting(tab == .chat)
        .accessibilityHidden(tab != .chat)
      if !needsPairing {
        projectsContent
          .opacity(tab == .projects ? 1 : 0)
          .allowsHitTesting(tab == .projects)
          .accessibilityHidden(tab != .projects)
      }
    }
    .animation(reduceMotion ? nil : NessaMotion.standard(), value: tab)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    // Back on home from a chat, no field here holds the keyboard: one left up by the chat
    // would float over the greeting with nothing to type into.
    .onAppear {
      NessaKeyboard.dismiss()
      composer.restoreReturned()
    }
    .nessaDismissesKeyboard(onChangeOf: tab)
    .onChange(of: tab) { _, next in
      if next != .projects {
        searchingProjects = false
        projectQuery = ""
      }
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
    .messagesBar(edge: .bottom) { bottomBar }
    // Hidden, but named: a screen opened from Home lists it by name in the back button's
    // long-press history menu, while that back button stays a bare chevron.
    .navigationTitle(NessaScreenTitle.home)
    .nessaChevronBackButton()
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

  @ViewBuilder private var bottomBar: some View {
    if tab == .chat && !needsPairing {
      homeComposerStack
        .padding(.bottom, NessaSpacing.xs)
        // A dark ground under the composer keeps it clear of what scrolls behind it.
        .background {
          LinearGradient(
            stops: [
              .init(color: MessagesStyle.background, location: 0),
              .init(color: MessagesStyle.background.opacity(0.92), location: 0.65),
              .init(color: MessagesStyle.background.opacity(0), location: 1),
            ], startPoint: .bottom, endPoint: .top
          )
          .ignoresSafeArea(edges: .bottom)
          .allowsHitTesting(false)
        }
    }
  }

  private var homeComposerStack: some View {
    VStack(spacing: NessaSpacing.xs) {
      if let reason = composer.blockedReason {
        MessagesStatusPill(reason, working: false)
      }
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

  private var chatContent: some View {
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
  }

  private var projectsContent: some View {
    let trimmed = projectQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    let matchedGroups = gateways.projects.compactMap {
      group -> ProjectGroup<GatewayItem<NessaChannel>>? in
      let matched = trimmed.isEmpty
        ? group.channels
        : group.channels.filter { $0.value.name.localizedCaseInsensitiveContains(trimmed) }
      guard !matched.isEmpty else { return nil }
      return ProjectGroup(computer: group.computer, headed: group.headed, channels: matched)
    }
    let pinnedGroups = matchedGroups.compactMap {
      group -> ProjectGroup<GatewayItem<NessaChannel>>? in
      let pinned = group.channels.filter { item in
        gateways.store(for: item.gateway)?.isProjectPinned(item.value.channelId) == true
      }
      guard !pinned.isEmpty else { return nil }
      return ProjectGroup(computer: group.computer, headed: group.headed, channels: pinned)
    }
    let otherGroups = matchedGroups.compactMap {
      group -> ProjectGroup<GatewayItem<NessaChannel>>? in
      let unpinned = group.channels.filter { item in
        gateways.store(for: item.gateway)?.isProjectPinned(item.value.channelId) != true
      }
      guard !unpinned.isEmpty else { return nil }
      return ProjectGroup(computer: group.computer, headed: group.headed, channels: unpinned)
    }

    let activity = gateways.projectActivity(on: matchedGroups)
    return ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        Text("Projects")
          .font(AgentDetailsStyle.title)
          .foregroundStyle(MessagesStyle.foreground)
          .padding(.horizontal, MessagesStyle.horizontal)
          .padding(.top, NessaSpacing.md)
          .padding(.bottom, NessaSpacing.sm)
          .accessibilityAddTraits(.isHeader)

        if searchingProjects {
          HStack(spacing: NessaSpacing.xs) {
            NessaIcon(.search, size: MessagesStyle.rowIcon)
              .foregroundStyle(MessagesStyle.secondary)
            TextField("Search projects", text: $projectQuery)
              .font(MessagesStyle.body)
              .foregroundStyle(MessagesStyle.foreground)
            if !projectQuery.isEmpty {
              Button { projectQuery = "" } label: {
                Image(systemName: "xmark.circle.fill")
                  .font(MessagesStyle.smallIcon)
                  .foregroundStyle(MessagesStyle.secondary)
              }
              .buttonStyle(.nessaPress)
              .accessibilityLabel("Clear search")
            }
          }
          .padding(.horizontal, NessaSpacing.sm)
          .frame(minHeight: MessagesStyle.controlHeight)
          .nessaCard()
          .padding(.horizontal, MessagesStyle.horizontal)
          .padding(.bottom, NessaSpacing.sm)
        }

        if matchedGroups.isEmpty {
          Text(trimmed.isEmpty ? "No projects yet." : "No projects matching “\(trimmed)”.")
            .font(MessagesStyle.body)
            .foregroundStyle(MessagesStyle.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, NessaSpacing.xl)
        } else {
          if !pinnedGroups.isEmpty {
            homeProjectSection("Pinned")
            ForEach(Array(pinnedGroups.enumerated()), id: \.offset) { _, group in
              if group.headed, let computer = group.computer {
                MacGroupHeader(computer: computer)
                  .padding(.horizontal, NessaSpacing.xs)
              }
              ForEach(group.channels) { item in
                homeProjectRow(item, activity: activity[item.id] ?? ProjectActivity())
              }
            }
          }
          if !otherGroups.isEmpty {
            if !pinnedGroups.isEmpty {
              homeProjectSection("All")
            }
            ForEach(Array(otherGroups.enumerated()), id: \.offset) { _, group in
              if group.headed, let computer = group.computer {
                MacGroupHeader(computer: computer)
                  .padding(.horizontal, NessaSpacing.xs)
              }
              ForEach(group.channels) { item in
                homeProjectRow(item, activity: activity[item.id] ?? ProjectActivity())
              }
            }
          }
        }
      }
      .padding(.bottom, NessaSpacing.xl)
    }
    .nessaDragDismissesKeyboard()
    .messagesScrollEdges()
  }

  private func homeProjectSection(_ title: String) -> some View {
    Text(title)
      .font(MessagesStyle.sidebarSection)
      .foregroundStyle(MessagesStyle.secondary)
      .padding(.horizontal, MessagesStyle.horizontal)
      .padding(.top, NessaSpacing.md)
      .padding(.bottom, NessaSpacing.xxs)
      .accessibilityAddTraits(.isHeader)
  }

  private func homeProjectRow(
    _ item: GatewayItem<NessaChannel>, activity: ProjectActivity
  ) -> some View {
    let channel = item.value
    let owner = gateways.store(for: item.gateway)
    let unread = activity.unread
    let waiting = activity.waiting
    let latestMs = activity.latestMs
    let pinned = owner?.isProjectPinned(channel.channelId) == true

    return Button { onOpenProject(item) } label: {
      HStack(spacing: NessaSpacing.sm) {
        NessaIcon(.folder)
          .frame(width: MessagesStyle.sidebarIcon)
          .foregroundStyle(MessagesStyle.secondary)
        Text(channel.name)
          .font(MessagesStyle.sidebarRow.weight(unread || waiting ? .semibold : .regular))
          .foregroundStyle(unread || waiting ? MessagesStyle.foreground : MessagesStyle.foreground.opacity(0.9))
          .lineLimit(1)
          .truncationMode(.tail)
        Spacer(minLength: NessaSpacing.xs)
        if waiting {
          Text("Waiting")
            .font(MessagesStyle.caption)
            .foregroundStyle(MessagesStyle.secondary)
        } else if let latestMs {
          Text(homeProjectDate(latestMs))
            .font(MessagesStyle.caption)
            .foregroundStyle(MessagesStyle.secondary)
        }
      }
      .padding(.horizontal, MessagesStyle.horizontal)
      .frame(minHeight: MessagesStyle.sidebarRowHeight + NessaSpacing.xxs)
      .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
    .contextMenu {
      if let owner {
        Button {
          withAnimation(reduceMotion ? nil : NessaMotion.standard()) {
            owner.toggleProjectPin(channel.channelId)
          }
        } label: {
          Label(pinned ? "Unpin project" : "Pin project", systemImage: pinned ? "pin.slash" : "pin")
        }
      }
    }
  }

  private func homeProjectDate(_ updatedAtMs: Double) -> String {
    let elapsed = max(0, now.timeIntervalSince1970 - updatedAtMs / 1000)
    if elapsed < 60 { return "now" }
    if elapsed < 3600 { return "\(Int(elapsed / 60))m" }
    if elapsed < 86_400 { return "\(Int(elapsed / 3600))h" }
    let date = Date(timeIntervalSince1970: updatedAtMs / 1000)
    return date.formatted(.dateTime.month(.abbreviated).day())
  }

  private var topBar: some View {
    HStack {
      if let onMenu {
        Button(action: onMenu) {
          NessaIcon(.menu)
            .frame(width: MessagesStyle.homeButton, height: MessagesStyle.homeButton)
            // The whole disc takes the tap, not only the icon's thin strokes.
            .contentShape(Circle())
            .messagesGlass()
        }
        .buttonStyle(.nessaPress)
        .accessibilityLabel("Open sidebar")
      }
      Spacer()
      if tab == .projects {
        Button {
          withAnimation(reduceMotion ? nil : NessaMotion.standard()) {
            searchingProjects.toggle()
            if !searchingProjects { projectQuery = "" }
          }
        } label: {
          NessaIcon(.search)
            .frame(width: MessagesStyle.homeButton, height: MessagesStyle.homeButton)
            .contentShape(Circle())
            .messagesGlass()
        }
        .buttonStyle(.nessaPress)
        .accessibilityLabel(searchingProjects ? "Close search" : "Search projects")
      } else {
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
    }
    .foregroundStyle(MessagesStyle.foreground)
    .padding(.horizontal, NessaSpacing.md)
    // On an opened Duo, on the line of the sidebar's title.
    .frame(height: column == .detail ? WorkScreenStyle.titleHeight : nil)
    .padding(.top, column == .detail ? WorkScreenStyle.titleTop : NessaSpacing.xs)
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
    return "Message \(recipient)"
  }

  /// Not connected, not on the way back, and no Mac or organization to connect to.
  private var needsPairing: Bool {
    !store.connected && !store.isConnecting && desktop.current == nil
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
