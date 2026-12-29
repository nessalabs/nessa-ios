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
    [paths.active, columns?.list ?? []].contains { path in
      NessaRoute.showsTasks(path, chosen: projectTabs) {
        gateways.tasks(for: $0)?.available == true
      }
    }
  }
  /// The tab each project page in the stack has chosen; a page not here shows Threads.
  @State private var projectTabs: [GatewayItemID: ProjectPageTab] = [:]
  @AppStorage("nessaGatewayAddress") private var address = "ws://127.0.0.1:7420/connection"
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
  @State private var reviews: ChangeReviews
  @State private var alerts: WorkAlertsModel
  /// Home's draft and the computer a new chat goes to, shared with the sidebar's New chat.
  @State private var homeComposer: HomeComposerModel
  @State private var homeDictation: DictationViewModel
  @State private var paths = HomePaths()

  /// The window's size, which decides between one screen and an opened Duo's columns.
  @State private var window = CGSize.zero
  /// The sidebar stands beside the columns, where there is room; put away by the person.
  @State private var sidebarBeside = true
  /// The decision a pager moved on to by itself, and the one it was opened at.
  @State private var paged: (from: GatewayItemID, to: GatewayItemID)?
  private var wide: Bool { WorkspaceStyle.fits(window) }
  private var showsSidebarBeside: Bool { wide && sidebarFits && sidebarBeside }
  private var sidebarFits: Bool { window.width >= WorkspaceStyle.besideMinimum }
  private var columns: WorkspaceColumns? { columns(for: paths) }
  private func columns(for paths: HomePaths) -> WorkspaceColumns? {
    wide ? WorkspaceColumns(paths.active, project: project(of:)) : nil
  }
  /// The project a chat belongs to, by its computer's own list.
  private func project(of chat: GatewayItemID) -> GatewayItem<NessaChannel>? {
    guard let store = gateways.store(for: chat.gateway),
      let channel = store.conversations.first(where: { $0.id == chat.raw })?.channelId
    else { return nil }
    return gateways.projects.lazy.flatMap(\.channels)
      .first { $0.gateway == chat.gateway && $0.value.channelId == channel }
  }

  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  public init(dependencies: NessaDependencies) {
    self.dependencies = dependencies
    let gateways = dependencies.makeGatewaysViewModel()
    let outgoing = OutgoingMessagesViewModel()
    _gateways = State(initialValue: gateways)
    _alerts = State(initialValue: dependencies.makeWorkAlerts(for: gateways))
    _outgoing = State(initialValue: outgoing)
    _reviews = State(initialValue: ChangeReviews(preferences: dependencies.preferences))
    _homeComposer = State(
      initialValue: HomeComposerModel(gateways: gateways, outgoing: outgoing))
    let linkStore = dependencies.makeDesktopLinkViewModel()
    _linkStore = State(initialValue: linkStore)
    _cloudStore = State(initialValue: dependencies.makeNessaCloudViewModel(link: linkStore))
    _organizationStore = State(
      wrappedValue: dependencies.makeOrganizationSignInViewModel())
    _homeDictation = State(initialValue: dependencies.makeDictationViewModel())
  }

  private var activeTasks: (active: Int, action: () -> Void)? {
    guard gateways.tasksAvailable else { return nil }
    let counts = gateways.tasks.counts(projectID: nil, filter: gateways.shownFilter)
    return (counts[.active] ?? 0, { show([.tasks(project: nil)]) })
  }
  private func sidebarPane(onHide: (() -> Void)? = nil) -> some View {
    NessaSidebar(
      gateways: gateways,
      onDecisions: { show([.decisions]) },
      onAgents: { show([.agents]) },
      tasks: activeTasks,
      onChannel: showChannel,
      onOpenChat: showChat,
      canStartNewChat: homeComposer.canStart,
      onNewChat: startChatFromSidebar,
      onSettings: { show([.settings]) },
      listsProjects: wide,
      onHide: onHide)
  }
  private func showChannel(_ channel: GatewayItem<NessaChannel>) {
    paths.tab = .projects
    show([.channel(channel)])
  }
  private func showChat(_ id: GatewayItemID) {
    paths.tab = .chat
    show([.chat(id: id, focusComposer: false)])
  }
  private func showAlerted(_ target: WorkAlertsModel.Target) {
    switch target {
    case .chat(let id): showChat(id)
    case .handoff(let id, let gateway):
      paths.tab = .chat
      show([.place(.handoff(id), on: gateway)])
    }
  }
  private func startChatFromSidebar() {
    paths.tab = .chat
    newChatFromSidebar()
  }

  // One chain of all of these is more than the compiler type-checks in its time limit,
  // so each step is a view of its own.
  public var body: some View {
    followingScreens
      // Text follows the phone's text size, up to where rows and bars still hold together.
      .dynamicTypeSize(...DynamicTypeSize.accessibility2)
      // A light tap on every step back, by the back button or the edge swipe: the stack lost
      // its top and kept the rest. The sidebar replacing the stack is not a step back.
      .sensoryFeedback(.impact(weight: .light), trigger: paths.active) { old, new in
        new.count < old.count && Array(old.prefix(new.count)) == new
      }
      // A route change (a push, a pop, a chat switched from the sidebar) puts the keyboard away,
      // so a field on the screen left behind doesn't keep it up over the next one. A chat opened
      // to type in is left alone: its composer takes the keyboard.
      .onChange(of: paths.active) { old, new in
        if NessaRoute.dismissesKeyboard(from: old, to: new) { NessaKeyboard.dismiss() }
        // A project page left behind starts again on Threads when opened again.
        let open = Set(paths.all.compactMap { route -> GatewayItemID? in
          if case .projectThreads(let item) = route { return item.id }
          return nil
        })
        let kept = projectTabs.filter { open.contains($0.key) }
        if kept != projectTabs { projectTabs = kept }
      }
  }

  /// The home screen with the sidebar under it.
  private var home: some View {
    // The edge drag opens the sidebar only on the home screen; anywhere deeper it is the
    // system's swipe back.
    NessaSideDrawer(
      isOpen: $sidebar, edgeDragEnabled: wide ? !sidebarFits : paths.active.isEmpty,
      openWidth: wide ? WorkspaceStyle.drawer : nil
    ) {
      sidebarPane()
    } content: {
      screens
    }
    .onGeometryChange(for: CGSize.self) { geometry in
      let insets = geometry.safeAreaInsets
      return CGSize(
        width: geometry.size.width + insets.leading + insets.trailing,
        height: geometry.size.height + insets.top + insets.bottom)
    } action: {
      window = $0
    }
    .preferredColorScheme(.dark)
    .tint(MessagesStyle.foreground)
  }

  /// One screen on a phone, columns on an opened Duo, with what opens over either.
  private var screens: some View {
    Group {
      if let columns { workspace(columns) } else { stack }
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

  /// Home, moved to the way in the phone keeps.
  private var connecting: some View {
    home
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
  }

  /// Connected home, with alerts for what happens in the chats that are not on screen.
  private var alerting: some View {
    connecting
      .onAppear { alerts.start(open: showAlerted) }
      .onOpenURL { alerts.open($0) }
      .onChange(of: chatsOnScreen, initial: true) { _, shown in alerts.shown = shown }
      // A chat that was covered when its screen was taken away has no way out to finish; one in
      // view is let go once it is gone (`left`).
      .onChange(of: paths) { old, _ in
        let seen = chatsOnScreen(in: old)
        for chat in old.all.compactMap(old.keptChat(of:)) where !seen.contains(chat) { letGo(chat) }
      }
  }
  private var chatsOnScreen: Set<GatewayItemID> { chatsOnScreen(in: paths) }
  private func chatsOnScreen(in paths: HomePaths) -> Set<GatewayItemID> {
    Set([paths.active.last, columns(for: paths)?.detail].compactMap(\.self)
      .compactMap(paths.shownChat(of:)))
  }

  /// The same, with each computer told what is on screen.
  private var followingScreens: some View {
    alerting
      // Every live computer's task feed is followed while and only while a Tasks screen
      // (list or detail) is on top.
      .onChange(of: isTasksScreenVisible, initial: true) { _, visible in
        gateways.setTasksVisible(visible)
      }
      // Task counts shown outside Tasks are read again (when stale) as they come into view.
      .onChange(of: sidebar) { _, open in
        if open { gateways.refreshTaskCounts() }
      }
      .onChange(of: paths.active.last) { _, top in
        if case .channel = top { gateways.refreshTaskCounts() }
      }
      .task(id: scenePhase) {
        guard !Task.isCancelled else { return }
        if scenePhase == .background {
          await alerts.left()
        } else if scenePhase == .active {
          await alerts.entered()
        }
      }
      .onChange(of: gateways.gatewayScopeRevisions) { oldScopes, newScopes in
        let affected = GatewaysViewModel.affectedGateways(from: oldScopes, to: newScopes)
        paths.prune(removing: affected)
        gateways.noteScopeChange()
      }
  }

  /// A screen is gone from view, its way out finished. A chat only covered by another screen,
  /// or open in the other tab, was not left.
  private func left(_ route: NessaRoute) {
    if let chat = paths.keptChat(of: route) { letGo(chat) }
  }
  private func letGo(_ chat: GatewayItemID) {
    guard !paths.holds(chat: chat) else { return }
    gateways.destination(for: chat.gateway)?.store.readerLeft(chat.raw)
  }

  /// The screen one route shows.
  @ViewBuilder private func destination(
    for route: NessaRoute, in tab: NessaHomeTab, after base: [NessaRoute]? = nil,
    shown: NessaRoute? = nil
  ) -> some View {
    switch route {
    case .chat(let id, let focusComposer, let inPlace):
      GatewayRouteContent(destination: gateways.destination(for: id.gateway)) { owner in
        NessaThreadView(
          store: owner.store, outgoing: outgoing, conversationID: id.raw,
          gatewayEntry: owner.entry,
          dictation: dependencies.makeDictationViewModel(), autoFocusComposer: focusComposer,
          fadesIn: inPlace, work: work(at: owner, in: tab, after: base, shown: shown))
      }
    case .decisions:
      DecisionsView(
        gateways: gateways,
        onOpen: { id in append(.chat(id: id, focusComposer: false), in: tab, after: base) },
        onInspect: { id, project in append(.decision(id: id, project: project), in: tab, after: base) },
        shown: asked(in: shown))
    case .decision(let id, let project):
      GatewayRouteContent(destination: gateways.destination(for: id.gateway)) { _ in
        // Opening the chat replaces the pager, so going back returns to the inbox.
        DecisionPager(
          gateways: gateways, startID: id, project: project,
          onShow: { paged = (id, $0) },
          onDone: { paths.replaceTop(route, with: nil, in: tab) }
        ) { opened in
          paths.removeLast(in: tab)
          append(.chat(id: opened, focusComposer: false), in: tab, after: base)
        }
      }
    case .agents:
      AgentsView(
        gateways: gateways,
        onOpen: { id in append(.chat(id: id, focusComposer: false), in: tab, after: base) },
        onRead: { id in append(.decision(id: id, project: nil), in: tab, after: base) },
        shown: asked(in: shown) ?? shown?.conversationID)
    case .tasks(let project):
      if let project {
        GatewayRouteContent(destination: gateways.destination(for: project.gateway)) { _ in
          TasksView(
            gateways: gateways, project: project, shown: shown?.taskID,
            onOpen: { append(.task($0), in: tab, after: base) })
        }
      } else {
        TasksView(
          gateways: gateways, project: nil, shown: shown?.taskID,
          onOpen: { append(.task($0), in: tab, after: base) })
      }
    case .task(let id):
      GatewayRouteContent(destination: gateways.destination(for: id.gateway)) { owner in
        TaskDetailView(
          tasks: owner.tasks, store: owner.store, taskID: id.raw,
          computerLabel: gateways.showsComputerSwitcher ? gateways.label(for: id.gateway) : nil,
          onOpenChat: { work(at: owner, in: tab, after: base).openChat($0) })
      }
    case .place(let place, let gateway):
      GatewayRouteContent(destination: gateways.destination(for: gateway)) { owner in
        ProjectPlaceView(
          place: place,
          context: work(at: owner, in: tab, showing: route, after: base, shown: shown))
      }
    case .channel(let item):
      GatewayRouteContent(destination: gateways.destination(for: item.gateway)) { owner in
        let channel = item.value
        ChannelChatsView(
          store: owner.store, channel: channel, gatewayEntry: owner.entry,
          dictation: dependencies.makeDictationViewModel(),
          outgoing: outgoing,
          onOpen: { rawID in
            append(
              .chat(
                id: GatewayItemID(gateway: item.gateway, raw: rawID), focusComposer: false),
              in: tab, after: base)
          },
          onStart: { first, coordinator in
            outgoing.start(
              first, channel: channel.channelId,
              conversationID: coordinator, agent: channel.agent,
              entry: owner.entry, store: owner.store)
          },
          onShowThreads: { append(.projectThreads(item), in: tab, after: base) },
          onShown: { rawID in
            paths.note(
              project: item.id, opensAt: GatewayItemID(gateway: item.gateway, raw: rawID))
          },
          work: work(at: owner, in: tab, after: base, shown: shown))
      }
    case .projectThreads(let item):
      GatewayRouteContent(destination: gateways.destination(for: item.gateway)) { owner in
        let channel = item.value
        ProjectThreadsView(
          store: owner.store, channel: channel, gatewayEntry: owner.entry,
          dictation: dependencies.makeDictationViewModel(),
          outgoing: outgoing,
          onOpen: { rawID in
            append(
              .chat(
                id: GatewayItemID(gateway: item.gateway, raw: rawID), focusComposer: false),
              in: tab, after: base)
          },
          onStart: {
            start($0, channel: channel.channelId, at: owner, in: tab, after: base)
          },
          work: work(at: owner, in: tab, after: base, shown: shown),
          tasks: owner.tasks.available
            ? ProjectThreadsView.TasksTab(
              gateways: gateways,
              project: GatewayItemID(gateway: item.gateway, raw: channel.channelId),
              onOpen: { append(.task($0), in: tab, after: base) })
            : nil,
          tab: Binding(
            get: { projectTabs[item.id] ?? .threads },
            set: { projectTabs[item.id] = $0 }),
          shownChat: shown?.conversationID?.raw, shownTask: shown?.taskID)
      }
    case .settings:
      NessaSettingsView(
        store: store, desktop: linkStore, organization: organizationStore, cloud: cloudStore,
        onAccount: { append(.account, in: tab, after: base) },
        onOrganization: { append(.organization, in: tab, after: base) },
        onDevices: { append(.devices, in: tab, after: base) },
        onAlerts: { append(.alerts, in: tab, after: base) },
        onArchived: { append(.archived(gateways.currentGatewayID), in: tab, after: base) },
        onAbout: { append(.about, in: tab, after: base) },
        shown: shown)
    case .account:
      AccountView(cloud: cloudStore) { paths.replaceTop(.account, with: nil, in: tab) }
    case .organization:
      OrganizationDetailView(
        store: store, organization: organizationStore, onRouteChanged: { enter() },
        onSignedOut: { paths.replaceTop(.organization, with: nil, in: tab) })
    case .devices:
      DevicesView(
        store: store, gateways: gateways, desktop: linkStore, organization: organizationStore,
        cloud: cloudStore,
        onMacDetail: { append(.macDetail($0), in: tab, after: base) },
        onOrganization: { append(.organization, in: tab, after: base) },
        onConnect: connect(to:))
    case .macDetail(let id):
      MacDetailView(
        desktopID: id, store: store, gateways: gateways, desktop: linkStore,
        organization: organizationStore,
        onShowChats: { append(.linkedChats(id), in: tab, after: base) }, onConnect: connect,
        onSwitch: {
          linkStore.select(id)
          enter(asked: true)
        },
        canConnect: loaded || fixed, onRouteChanged: { enter() },
        onForgotten: { paths.replaceTop(.macDetail(id), with: nil, in: tab) })
    case .alerts:
      WorkAlertsView(alerts: alerts)
    case .about:
      AboutView()
    case .archived(let gateway):
      GatewayRouteContent(destination: gateways.destination(for: gateway)) { owner in
        ArchivedChatsView(store: owner.store) { rawID in
          append(
            .chat(id: GatewayItemID(gateway: gateway, raw: rawID), focusComposer: false),
            in: tab, after: base)
        }
      }
    case .linkedChats(let id):
      LinkedDesktopChatsView(desktopID: id, store: linkStore) {
        append(.linkedChat(id, $0), in: tab, after: base)
      }
    case .linkedChat(let desktopID, let id):
      LinkedDesktopThreadView(desktopID: desktopID, store: linkStore, conversationID: id)
    }
  }

  /// The decision open beside a list.
  private func asked(in shown: NessaRoute?) -> GatewayItemID? {
    guard case .decision(let id, _) = shown else { return nil }
    return paged?.from == id ? paged?.to : id
  }

  /// What the work screens of one computer get.
  private func work(
    at owner: GatewaysViewModel.Destination, in tab: NessaHomeTab, showing route: NessaRoute? = nil,
    after base: [NessaRoute]? = nil, shown: NessaRoute? = nil
  ) -> WorkContext {
    WorkContext(
      gateway: owner.gateway, store: owner.store, work: dependencies.work(for: owner.store),
      outgoing: outgoing, entry: owner.entry, reviews: reviews,
      makeDictation: dependencies.makeDictationViewModel,
      open: { append(.place($0, on: owner.gateway), in: tab, after: base) },
      replace: { place in
        guard let route else { return }
        replace(route, with: .place(place, on: owner.gateway), in: tab)
      },
      openChat: { id in
        let chat = GatewayItemID(gateway: owner.gateway, raw: id)
        paths[tab] = NessaRoute.opening(chat: chat, in: base ?? paths[tab])
      },
      close: { if let route { paths.replaceTop(route, with: nil, in: tab) } },
      shown: shown?.place, opened: base.map { $0.count < paths[tab].count } ?? false,
      computers: { gateways.computers },
      on: { id in
        gateways.destination(for: id).map {
          work(at: $0, in: tab, showing: route, after: base, shown: shown)
        }
      })
  }

  private var needsPairing: Bool {
    !store.connected && !store.isConnecting && linkStore.current == nil
      && organizationStore.organization == nil
  }

  private func homeScreen(tab: NessaHomeTab) -> some View {
    NessaHomeView(
      gateways: gateways, composer: homeComposer, desktop: linkStore,
      organization: organizationStore,
      dictation: homeDictation,
      tab: .constant(tab),
      onMenu: showsSidebarBeside ? nil : { openSidebar() },
      onPair: pair,
      onSignIn: signIn,
      onCompose: compose(at:),
      // Home turns into the chat it started, rather than sliding it in over itself.
      // A keyboard up as the message left stays up: the chat's composer takes it over.
      onOpenChat: { id, keyboardUp in
        paths.tab = .chat
        navigate(to: [.chat(id: id, focusComposer: keyboardUp, inPlace: true)], in: .chat)
      },
      onOpenProject: { project in
        paths.tab = .projects
        navigate(to: [.channel(project)], in: .projects)
      }
    )
  }

  private func tabStack(tab: NessaHomeTab, path: Binding<[NessaRoute]>) -> some View {
    NavigationStack(path: path) {
      homeScreen(tab: tab)
      // Pulling in from the trailing edge of Chat brings Projects over, like a project chat
      // pulls in its threads.
      .nessaTrailingEdgePull(icon: .folder, enabled: tab == .chat && !needsPairing) {
        switchTab(to: .projects)
      }
      // On Projects, a sideways swipe back toward the leading side returns to Chat. The
      // leading edge itself stays the sidebar's.
      .simultaneousGesture(
        DragGesture(minimumDistance: 24, coordinateSpace: .local)
          .onEnded { value in
            guard tab == .projects, paths.tab == .projects else { return }
            guard value.startLocation.x >= NessaDrawerStyle.edgeGrab else { return }
            let dx = value.translation.width
            guard dx > 0, abs(dx) > abs(value.translation.height) * 1.4 else { return }
            guard dx >= NessaEdgePullStyle.threshold
              || value.predictedEndTranslation.width >= NessaEdgePullStyle.flickDistance
            else { return }
            switchTab(to: .chat)
          },
        including: tab == .projects ? .all : .subviews
      )
      .navigationDestination(for: NessaRoute.self) { route in
        destination(for: route, in: tab).nessaChevronBackButton()
          .onDisappear { left(route) }
      }
    }
  }

  /// An opened Duo: the sidebar, the list and the thing opened from it. The sidebar leads
  /// everywhere the phone's bottom tabs do.
  private func workspace(_ columns: WorkspaceColumns) -> some View {
    let beside = showsSidebarBeside
    let reveal = beside ? [] : [WorkAction("Show sidebar", icon: .sidebar, run: openSidebar)]
    let back = { (path: [NessaRoute]?) -> [WorkAction] in
      guard let path else { return [] }
      return [WorkAction("Back", icon: .chevronLeft) { navigate(to: path) }]
    }
    let hasList = !columns.list.isEmpty
    return NessaWorkspace(width: window.width, sidebarShown: beside, listShown: hasList) {
      sidebarPane {
        withAnimation(reduceMotion ? nil : NessaDrawerStyle.motion) { sidebarBeside = false }
      }
    } list: {
      if let list = columns.list.last {
        column(.list, actions: reveal + back(columns.listBack)) {
          destination(for: list, in: paths.tab, after: columns.list, shown: columns.detail)
            .onDisappear { left(list) }.id(list)
        }
      }
    } detail: {
      if let detail = columns.detail {
        column(.detail, actions: (hasList ? [] : reveal) + back(columns.detailBack)) {
          destination(for: detail, in: paths.tab).onDisappear { left(detail) }.id(detail)
        }
      } else {
        column(.detail, actions: []) { homeScreen(tab: .chat) }
      }
    }
  }

  /// One column. The screen in it puts `actions` in front of its title, or on the right edge.
  private func column<Screen: View>(
    _ column: WorkColumn, actions: [WorkAction], @ViewBuilder screen: () -> Screen
  ) -> some View {
    NavigationStack { screen() }
    .environment(\.workColumn, column)
    .environment(
      \.listTitleWidth,
      column == .list
        ? showsSidebarBeside
          ? MessagesStyle.listTitleMaxWidth : MessagesStyle.wideListTitleMaxWidth
        : nil)
    .environment(\.columnActions, actions)
  }

  /// Projects goes away with the last computer, so Chat, where one is paired, stands in for it.
  private var chatShown: Bool { paths.tab == .chat || needsPairing }

  private var stack: some View {
    VStack(spacing: 0) {
      ZStack {
        tabStack(tab: .chat, path: $paths[.chat])
          .opacity(chatShown ? 1 : 0)
          .allowsHitTesting(chatShown)
          .accessibilityHidden(!chatShown)
        if !needsPairing {
          tabStack(tab: .projects, path: $paths[.projects])
            .opacity(paths.tab == .projects ? 1 : 0)
            .allowsHitTesting(paths.tab == .projects)
            .accessibilityHidden(paths.tab != .projects)
        }
      }
      // The keyboard covers the bar where it stands. Taking the bar out as it came and went moved
      // the page a second time.
      if !needsPairing {
        NessaHomeTabBar(
          [
            .init(id: NessaHomeTab.chat, icon: .chats, label: "Chat"),
            .init(id: NessaHomeTab.projects, icon: .folder, label: "Projects"),
          ],
          selection: Binding(
            get: { paths.tab },
            set: { next in
              if next == paths.tab {
                // Reselecting the active tab pops back to its root.
                if !paths[next].isEmpty { paths[next] = [] }
              } else {
                // Switching tabs preserves each tab's current view and scroll state.
                switchTab(to: next)
              }
            }
          )
        )
        .background(MessagesStyle.background.ignoresSafeArea(edges: .bottom))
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

  /// Moves to another bottom tab, keeping each tab's own stack where it was.
  private func switchTab(to next: NessaHomeTab) {
    guard next != paths.tab else { return }
    NessaKeyboard.dismiss()
    withAnimation(reduceMotion ? nil : NessaMotion.standard()) { paths.tab = next }
  }

  /// Opens `route`. From an opened Duo's list, `base` is the path up to that list, and `route`
  /// takes the place of what was open beside it.
  private func append(_ route: NessaRoute, in tab: NessaHomeTab, after base: [NessaRoute]? = nil) {
    if let base { return navigate(to: base + [route], in: tab) }
    paths[tab].append(route)
  }

  /// Shows `next` where `route` is on top, without a slide.
  private func replace(_ route: NessaRoute, with next: NessaRoute, in tab: NessaHomeTab) {
    var still = Transaction()
    still.disablesAnimations = true
    withTransaction(still) { paths.replaceTop(route, with: next, in: tab) }
  }

  private func openSidebar() {
    if wide && sidebarFits {
      withAnimation(reduceMotion ? nil : NessaDrawerStyle.motion) { sidebarBeside = true }
      return
    }
    withAnimation(reduceMotion ? nil : NessaDrawerStyle.motion) { sidebar = true }
  }

  private func closeSidebar() {
    withAnimation(reduceMotion ? nil : NessaDrawerStyle.motion) { sidebar = false }
  }

  /// Opens what the sidebar picked in place of whatever was open, as the sidebar closes.
  private func show(_ routes: [NessaRoute]) {
    navigate(to: routes, in: paths.tab)
    closeSidebar()
  }

  /// Moves the stack to `routes`: a chat just started on Home appears in Home's place without
  /// the stack's slide (see `NessaRoute.opensInPlace`); anything else moves as the system does.
  private func navigate(to routes: [NessaRoute], in tab: NessaHomeTab? = nil) {
    let target = tab ?? paths.tab
    withTransaction(NessaRoute.transaction(from: paths[target], to: routes)) {
      paths[target] = routes
    }
  }

  /// Opens a new chat with `first` already in it, while the chat is made and the message sent
  /// behind it: a slow or failed send shows in the chat, never in the composer it left.
  private func start(
    _ first: HomeFirstMessage, channel: String?, at owner: GatewaysViewModel.Destination,
    in tab: NessaHomeTab, after base: [NessaRoute]? = nil
  ) {
    let id = outgoing.start(first, channel: channel, entry: owner.entry, store: owner.store)
    append(
      .chat(id: GatewayItemID(gateway: owner.gateway, raw: id), focusComposer: false), in: tab,
      after: base)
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
