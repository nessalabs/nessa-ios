import NessaDesignSystem
import SwiftUI

/// Owns navigation and connection presentation: the home screen with the sidebar under it,
/// and the chats it opens. Screen layouts live in their own views.
public struct NessaMessagesView: View {
  @State private var gateways: GatewaysViewModel
  @State private var linkStore: DesktopLinkViewModel
  @State private var cloudStore: NessaCloudViewModel
  @State private var organizationStore: OrganizationSignInViewModel
  private let dependencies: NessaDependencies
  private var store: MessagesViewModel { gateways.current }
  /// Tasks are on top (a Tasks screen, or a project page on its Tasks tab): one buried under
  /// another pushed screen isn't followed.
  private var isTasksScreenVisible: Bool {
    NessaRoute.showsTasks(path, chosen: projectTabs) {
      gateways.tasks(for: $0)?.available == true
    }
  }
  /// The tab each project page in the stack has chosen; a page not here shows Threads.
  @State private var projectTabs: [GatewayItemID: ProjectPageTab] = [:]
  @AppStorage("nessaGatewayAddress") private var address = "ws://127.0.0.1:7420/session"
  @AppStorage("nessaSurfaceInstance") private var instance = ""
  @State private var pairing = false
  /// A Mac picked in Devices, which the pairing sheet connects to at once.
  @State private var pairingMac: CloudMac?
  /// The pairing sheet asked for the organization's sign-in, opened once it has closed.
  @State private var organizationNext = false
  @State private var signingIn = false
  /// Launch has read the organization and the paired Mac, so a way in can be chosen.
  @State private var loaded = false
  /// This run connects where launch was told to, and Connect goes back there.
  @State private var fixed = false
  /// The sidebar under the home screen is uncovered.
  @State private var sidebar = false
  /// What this phone sent that its chat doesn't show yet, including chats still being made.
  @State private var outgoing: OutgoingMessagesViewModel
  /// Home's draft and the computer a new chat goes to, shared with the sidebar's New chat.
  @State private var homeComposer: HomeComposerModel
  @State private var homeDictation: DictationViewModel
  @State private var path: [NessaRoute] = []
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  public init(dependencies: NessaDependencies) {
    self.dependencies = dependencies
    let gateways = dependencies.makeGatewaysViewModel()
    let outgoing = OutgoingMessagesViewModel()
    _gateways = State(initialValue: gateways)
    _outgoing = State(initialValue: outgoing)
    _homeComposer = State(
      initialValue: HomeComposerModel(gateways: gateways, outgoing: outgoing))
    let linkStore = dependencies.makeDesktopLinkViewModel()
    _linkStore = State(initialValue: linkStore)
    _cloudStore = State(initialValue: dependencies.makeNessaCloudViewModel(link: linkStore))
    _organizationStore = State(
      wrappedValue: dependencies.makeOrganizationSignInViewModel())
    _homeDictation = State(initialValue: dependencies.makeDictationViewModel())
  }
  public var body: some View {
    // The edge drag opens the sidebar only on the home screen; anywhere deeper it is the
    // system's swipe back.
    NessaSideDrawer(isOpen: $sidebar, edgeDragEnabled: path.isEmpty) {
      NessaSidebar(
        gateways: gateways,
        desktop: linkStore.current,
        organization: organizationStore.organization,
        onDecisions: { show([.decisions]) },
        onAgents: { show([.agents]) },
        tasks: gateways.tasksAvailable
          ? (
            gateways.tasks.counts(projectID: nil, filter: gateways.shownFilter)[.active] ?? 0,
            { show([.tasks(project: nil)]) }
          )
          : nil,
        onChannel: { show([.channel($0)]) },
        onOpenChat: { id in show([.chat(id: id, focusComposer: false)]) },
        canStartNewChat: homeComposer.canStart,
        onNewChat: newChatFromSidebar,
        onSettings: { show([.settings]) })
    } content: {
      stack
    }
    .preferredColorScheme(.dark)
    .tint(MessagesStyle.foreground)
    // Above the stack, not on a screen in it: a screen's tasks run again each time it comes
    // back into view, and connecting again would drop the live connection mid-transition.
    .task {
      if dependencies.mode == .development {
        fixed = true
        await gateways.connectAddress(
          "mock://development", credential: "", instance: "development")
        await cloudStore.load()
        return
      }
      if instance.isEmpty { instance = UUID().uuidString.lowercased() }
      // A fixed launch connection is the way in for this run; nothing moves it.
      if let connection = dependencies.launchConnection {
        fixed = true
        await gateways.connectAddress(
          connection.address, credential: connection.credential, instance: instance)
        if store.connected { address = connection.address }
        return
      }
      // Both are read, so each card shows what the phone keeps; `WayIn`
      // decides which one the session takes.
      await organizationStore.load()
      await linkStore.load()
      loaded = true
      enter()
      // Only for Settings and the pairing sheet: the account decides no way in.
      await cloudStore.load()
    }
    // A record read, made or removed moves the session to the way in the
    // phone now keeps; one made in the open pairing or sign-in sheet is the
    // person asking for it.
    .onChange(of: linkStore.current) { _, current in
      enter(made: pairing ? current.map(WayIn.desktop) : nil)
    }
    .onChange(of: linkStore.linkedDesktops) { _, _ in
      enter()
    }
    .onChange(of: organizationStore.organization) { _, organization in
      enter(made: signingIn ? organization.map(WayIn.organization) : nil)
    }
    .onChange(of: cloudStore.listedMacs) { _, macs in
      Task { await gateways.noteDirectoryRefresh(macs) }
    }
    // Every live computer's task feed is followed while and only while a Tasks screen
    // (list or detail) is on top.
    .onChange(of: isTasksScreenVisible, initial: true) { _, visible in
      gateways.setTasksVisible(visible)
    }
    // Task counts shown outside Tasks are read again (when stale) as they come into view.
    .onChange(of: sidebar) { _, open in
      if open { gateways.refreshTaskCounts() }
    }
    .onChange(of: path.last) { _, top in
      if case .channel = top { gateways.refreshTaskCounts() }
    }
    .task(id: scenePhase) {
      guard !Task.isCancelled else { return }
      if scenePhase == .background {
        await gateways.setForeground(false)
      } else if scenePhase == .active {
        await gateways.setForeground(true)
      }
    }
    .onChange(of: gateways.gatewayScopeRevisions) { oldScopes, newScopes in
      let affected = GatewaysViewModel.affectedGateways(from: oldScopes, to: newScopes)
      path = NessaRoute.pruning(path, removing: affected)
      gateways.noteScopeChange()
    }
    // A light tap on every step back, by the back button or the edge swipe: the stack lost
    // its top and kept the rest. The sidebar replacing the stack is not a step back.
    .sensoryFeedback(.impact(weight: .light), trigger: path) { old, new in
      new.count < old.count && Array(old.prefix(new.count)) == new
    }
    // A route change (a push, a pop, a chat switched from the sidebar) puts the keyboard away,
    // so a field on the screen left behind doesn't keep it up over the next one. A chat opened
    // to type in is left alone: its composer takes the keyboard.
    .onChange(of: path) { old, new in
      if NessaRoute.dismissesKeyboard(from: old, to: new) { NessaKeyboard.dismiss() }
      // A project page left behind starts again on Threads when opened again.
      let open = Set(new.compactMap { route -> GatewayItemID? in
        if case .projectThreads(let item) = route { return item.id }
        return nil
      })
      let kept = projectTabs.filter { open.contains($0.key) }
      if kept != projectTabs { projectTabs = kept }
    }
  }

  private var stack: some View {
    NavigationStack(path: $path) {
      NessaHomeView(
        gateways: gateways, composer: homeComposer, desktop: linkStore,
        organization: organizationStore,
        dictation: homeDictation,
        onMenu: openSidebar,
        onPair: pair,
        onSignIn: signIn,
        onCompose: compose(at:),
        // Home turns into the chat it started, rather than sliding it in over itself.
        // A keyboard up as the message left stays up: the chat's composer takes it over.
        onOpenChat: { id, keyboardUp in
          navigate(to: [.chat(id: id, focusComposer: keyboardUp, inPlace: true)])
        }
      )
      .navigationDestination(for: NessaRoute.self) { route in
        switch route {
        case .chat(let id, let focusComposer, let inPlace):
          GatewayRouteContent(destination: gateways.destination(for: id.gateway)) { owner in
            NessaThreadView(
              store: owner.store, outgoing: outgoing, conversationID: id.raw,
              gatewayEntry: owner.entry,
              dictation: dependencies.makeDictationViewModel(), autoFocusComposer: focusComposer,
              fadesIn: inPlace)
          }
        case .decisions:
          DecisionsView(
            gateways: gateways,
            onOpen: { id in path.append(.chat(id: id, focusComposer: false)) },
            onInspect: { id, project in path.append(.decision(id: id, project: project)) })
        case .decision(let id, let project):
          GatewayRouteContent(destination: gateways.destination(for: id.gateway)) { _ in
            // Opening the chat replaces the pager, so going back returns to the inbox.
            DecisionPager(gateways: gateways, startID: id, project: project) { opened in
              path.removeLast()
              path.append(.chat(id: opened, focusComposer: false))
            }
          }
        case .agents:
          AgentsView(
            gateways: gateways, onOpen: { id in path.append(.chat(id: id, focusComposer: false)) })
        case .tasks(let project):
          if let project {
            GatewayRouteContent(destination: gateways.destination(for: project.gateway)) { _ in
              TasksView(
                gateways: gateways, project: project,
                onOpen: { path.append(.task($0)) })
            }
          } else {
            TasksView(
              gateways: gateways, project: nil,
              onOpen: { path.append(.task($0)) })
          }
        case .task(let id):
          GatewayRouteContent(destination: gateways.destination(for: id.gateway)) { owner in
            TaskDetailView(
              tasks: owner.tasks, store: owner.store, taskID: id.raw,
              computerLabel: gateways.showsComputerSwitcher ? gateways.label(for: id.gateway) : nil)
          }
        case .channel(let item):
          GatewayRouteContent(destination: gateways.destination(for: item.gateway)) { owner in
            let channel = item.value
            ChannelChatsView(
              store: owner.store, channel: channel, gatewayEntry: owner.entry,
              dictation: dependencies.makeDictationViewModel(),
              outgoing: outgoing,
              onOpen: { rawID in
                path.append(
                  .chat(
                    id: GatewayItemID(gateway: item.gateway, raw: rawID), focusComposer: false))
              },
              // The default channel is no stored channel: a chat made without one lands there.
              onStart: { first, coordinator in
                outgoing.start(
                  first, channel: channel.isDefault ? nil : channel.channelId,
                  conversationID: coordinator, agent: channel.agent,
                  entry: owner.entry, store: owner.store)
              },
              onShowThreads: { path.append(.projectThreads(item)) })
          }
        case .projectThreads(let item):
          GatewayRouteContent(destination: gateways.destination(for: item.gateway)) { owner in
            let channel = item.value
            ProjectThreadsView(
              store: owner.store, channel: channel, gatewayEntry: owner.entry,
              dictation: dependencies.makeDictationViewModel(),
              outgoing: outgoing,
              onOpen: { rawID in
                path.append(
                  .chat(
                    id: GatewayItemID(gateway: item.gateway, raw: rawID), focusComposer: false))
              },
              onStart: {
                start($0, channel: channel.isDefault ? nil : channel.channelId, at: owner)
              },
              tasks: owner.tasks.available
                ? ProjectThreadsView.TasksTab(
                  gateways: gateways,
                  project: GatewayItemID(gateway: item.gateway, raw: channel.channelId),
                  onOpen: { path.append(.task($0)) })
                : nil,
              tab: Binding(
                get: { projectTabs[item.id] ?? .threads },
                set: { projectTabs[item.id] = $0 }))
          }
        case .settings:
          NessaSettingsView(
            store: store, desktop: linkStore, organization: organizationStore, cloud: cloudStore,
            onAccount: { path.append(.account) },
            onOrganization: { path.append(.organization) },
            onDevices: { path.append(.devices) },
            onArchived: { path.append(.archived(gateways.currentGatewayID)) },
            onAbout: { path.append(.about) })
        case .account:
          AccountView(cloud: cloudStore) { pop(.account) }
        case .organization:
          OrganizationDetailView(
            store: store, organization: organizationStore, onRouteChanged: { enter() },
            onSignedOut: { pop(.organization) })
        case .devices:
          DevicesView(
            store: store, gateways: gateways, desktop: linkStore, organization: organizationStore,
            cloud: cloudStore,
            onMacDetail: { path.append(.macDetail($0)) },
            onOrganization: { path.append(.organization) },
            onConnect: connect(to:))
        case .macDetail(let id):
          MacDetailView(
            desktopID: id, store: store, gateways: gateways, desktop: linkStore,
            organization: organizationStore,
            onShowChats: { path.append(.linkedChats(id)) }, onConnect: connect,
            onSwitch: {
              linkStore.select(id)
              enter(asked: true)
            },
            canConnect: loaded || fixed, onRouteChanged: { enter() },
            onForgotten: { pop(.macDetail(id)) })
        case .about:
          AboutView()
        case .archived(let gateway):
          GatewayRouteContent(destination: gateways.destination(for: gateway)) { owner in
            ArchivedChatsView(store: owner.store) { rawID in
              path.append(
                .chat(id: GatewayItemID(gateway: gateway, raw: rawID), focusComposer: false))
            }
          }
        case .linkedChats(let id):
          LinkedDesktopChatsView(desktopID: id, store: linkStore) {
            path.append(.linkedChat(id, $0))
          }
        case .linkedChat(let desktopID, let id):
          LinkedDesktopThreadView(desktopID: desktopID, store: linkStore, conversationID: id)
        }
      }
      .sheet(
        isPresented: $pairing,
        onDismiss: {
          pairingMac = nil
          if organizationNext {
            organizationNext = false
            signIn()
          }
        }
      ) {
        PairWithDesktopView(
          store: linkStore, cloud: cloudStore, organization: organizationStore,
          chosen: pairingMac
        ) {
          organizationNext = true
          pairing = false
        }
        .presentationBackground(MessagesStyle.background)
      }
      .sheet(isPresented: $signingIn) {
        OrganizationSignInView(store: organizationStore)
          .presentationBackground(MessagesStyle.background)
      }
      .alert(
        "Nessa connection",
        isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })
      ) {
        Button("OK") { store.error = nil }
      } message: {
        Text(store.error ?? "")
      }
    }
  }

  /// Moves the session to the way in the phone keeps, once launch has read
  /// both records; `GatewaysViewModel` keeps one live entry at a time.
  private func enter(made: WayIn? = nil, asked: Bool = false) {
    guard loaded else { return }
    let desktops = linkStore.linkedDesktops
    let currentDesktopID = linkStore.current?.id
    let organization = organizationStore.organization
    let savedAddress = address
    let surfaceInstance = instance
    Task {
      await gateways.sync(
        desktops: desktops,
        currentDesktopID: currentDesktopID,
        organization: organization,
        instance: surfaceInstance,
        savedAddress: savedAddress,
        made: made,
        asked: asked
      )
    }
  }

  private func connect() {
    if fixed {
      Task { await gateways.reconnectCurrent() }
    } else {
      enter(asked: true)
    }
  }

  private func signIn() {
    organizationStore.reset()
    signingIn = true
  }

  private func pair() {
    linkStore.reset()
    pairingMac = nil
    pairing = true
  }

  /// Connect to `mac`, picked in Devices: the pairing sheet shows the approval on that Mac.
  private func connect(to mac: CloudMac) {
    linkStore.reset()
    pairingMac = mac
    pairing = true
  }

  /// Back from `route`'s page when what it showed is gone, if it is still on top.
  private func pop(_ route: NessaRoute) {
    if path.last == route { path.removeLast() }
  }

  private func openSidebar() {
    withAnimation(reduceMotion ? nil : NessaDrawerStyle.motion) { sidebar = true }
  }

  private func closeSidebar() {
    withAnimation(reduceMotion ? nil : NessaDrawerStyle.motion) { sidebar = false }
  }

  /// Opens what the sidebar picked in place of whatever was open, as the sidebar closes.
  private func show(_ routes: [NessaRoute]) {
    navigate(to: routes)
    closeSidebar()
  }

  /// Moves the stack to `routes`: a chat just started on Home appears in Home's place without
  /// the stack's slide (see `NessaRoute.opensInPlace`); anything else moves as the system does.
  private func navigate(to routes: [NessaRoute]) {
    withTransaction(NessaRoute.transaction(from: path, to: routes)) { path = routes }
  }

  /// Opens a new chat with `first` already in it, while the chat is made and the message sent
  /// behind it: a slow or failed send shows in the chat, never in the composer it left.
  private func start(
    _ first: HomeFirstMessage, channel: String?, at owner: GatewaysViewModel.Destination
  ) {
    let id = outgoing.start(first, channel: channel, entry: owner.entry, store: owner.store)
    path.append(.chat(id: GatewayItemID(gateway: owner.gateway, raw: id), focusComposer: false))
  }

  /// A new, empty chat, opened with its composer ready on `owner`.
  private func compose(at owner: GatewaysViewModel.Destination) {
    Task {
      if let id = await homeComposer.create(at: owner) {
        show([.chat(id: id, focusComposer: true, inPlace: true)])
      }
    }
  }

  /// The sidebar's New chat: on the computer that is clear, else Home, which asks which
  /// computer (or says why the chosen one can't start), rather than picking one here.
  private func newChatFromSidebar() {
    if let owner = homeComposer.sidebarNewChat() {
      compose(at: owner)
    } else {
      show([])
    }
  }
}
