import NessaDesignSystem
import SwiftUI

/// Owns app-wide stores, connection and authentication lifecycle, alert/scene coordination,
/// modal sheets, and delegates all layout arrangement to ``ShellChooser``.
struct AppCoordinator: View {
  @State private var gateways: GatewaysViewModel
  @State private var linkStore: DesktopLinkViewModel
  @State private var cloudStore: NessaCloudViewModel
  @State private var organizationStore: OrganizationSignInViewModel
  @State private var outgoing: OutgoingMessagesViewModel
  @State private var reviews: ChangeReviews
  @State private var alerts: WorkAlertsModel
  @State private var homeComposer: HomeComposerModel
  @State private var homeDictation: DictationViewModel
  @State private var navigation = AppNavigation()

  @AppStorage("nessaGatewayAddress") private var address = "ws://127.0.0.1:7420/connection"
  @AppStorage("nessaSurfaceInstance") private var instance = ""
  @AppStorage(NessaAppearance.storageKey) private var appearanceRaw = NessaAppearance.system.rawValue
  @State private var pairing = false
  @State private var pairingMac: CloudMac?
  @State private var organizationNext = false
  @State private var signingIn = false
  @State private var showingSearch = false
  @State private var loaded = false
  @State private var fixed = false

  @State private var shell: AppShellKind = .phone
  @State private var windowSize: CGSize = .zero

  private let dependencies: NessaDependencies
  private var store: MessagesViewModel { gateways.current }

  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  init(dependencies: NessaDependencies) {
    self.dependencies = dependencies
    let gateways = dependencies.makeGatewaysViewModel()
    let outgoing = OutgoingMessagesViewModel()
    _gateways = State(initialValue: gateways)
    _alerts = State(initialValue: dependencies.makeWorkAlerts(for: gateways))
    _outgoing = State(initialValue: outgoing)
    _reviews = State(initialValue: ChangeReviews(preferences: dependencies.preferences))
    _homeComposer = State(
      initialValue: HomeComposerModel(gateways: gateways, outgoing: outgoing)
    )
    let linkStore = dependencies.makeDesktopLinkViewModel()
    _linkStore = State(initialValue: linkStore)
    _cloudStore = State(initialValue: dependencies.makeNessaCloudViewModel(link: linkStore))
    _organizationStore = State(
      wrappedValue: dependencies.makeOrganizationSignInViewModel()
    )
    _homeDictation = State(initialValue: dependencies.makeDictationViewModel())
  }

  private var wide: Bool { shell.isWorkspace }
  private var showsSidebarBeside: Bool { shell.supportsSidebarBeside && navigation.sidebarBeside }
  private var columns: WorkspaceColumns? {
    navigation.columns(for: navigation.paths, wide: wide, project: project(of:))
  }

  private var activeAppearance: NessaAppearance {
    NessaAppearance(rawValue: appearanceRaw) ?? .system
  }

  private var needsPairing: Bool {
    !store.connected && !store.isConnecting && linkStore.current == nil
      && organizationStore.organization == nil
  }

  /// Tasks are visible when on the Tasks tab root, a Tasks screen, or a project's Tasks tab.
  private var isTasksScreenVisible: Bool {
    if navigation.paths.tab == .tasks && navigation.paths.active.isEmpty {
      return true
    }
    return [navigation.paths.active, columns?.list ?? []].contains { path in
      NessaRoute.showsTasks(path, chosen: navigation.projectTabs) {
        gateways.tasks(for: $0)?.available == true
      }
    }
  }

  private var chatsOnScreen: Set<GatewayItemID> {
    navigation.chatsOnScreen(in: navigation.paths, wide: wide, project: project(of:))
  }

  var body: some View {
    followingScreens
      .dynamicTypeSize(...DynamicTypeSize.accessibility2)
      .sensoryFeedback(.impact(weight: .light), trigger: navigation.paths.active) { old, new in
        new.count < old.count && Array(old.prefix(new.count)) == new
      }
      .onChange(of: navigation.paths.active) { old, new in
        if NessaRoute.dismissesKeyboard(from: old, to: new) { NessaKeyboard.dismiss() }
        navigation.pruneProjectTabs()
      }
  }

  // MARK: - Lifecycle Chains

  private var rootShell: some View {
    ShellChooser(shell: $shell, windowSize: $windowSize) { activeShell, fullSize in
      shellContent(for: activeShell, size: fullSize)
    }
    .preferredColorScheme(activeAppearance.colorScheme)
    .tint(NessaColor.ink)
    .sheet(isPresented: $showingSearch) {
      SearchCoordinator(
        gateways: gateways,
        onOpenChat: { chatID in
          showingSearch = false
          navigation.openChat(chatID, reduceMotion: reduceMotion)
        },
        onClose: { showingSearch = false }
      )
      .presentationBackground(NessaColor.ground)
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
      .presentationBackground(NessaColor.ground)
    }
    .sheet(isPresented: $signingIn) {
      OrganizationSignInView(store: organizationStore)
        .presentationBackground(NessaColor.ground)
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

  private var connecting: some View {
    rootShell
      .task {
        if dependencies.mode == .development {
          fixed = true
          await gateways.connectAddress(
            "mock://development", credential: "", instance: "development"
          )
          await cloudStore.load()
          return
        }
        if instance.isEmpty { instance = UUID().uuidString.lowercased() }
        if let connection = dependencies.launchConnection {
          fixed = true
          await gateways.connectAddress(
            connection.address, credential: connection.credential, instance: instance
          )
          if store.connected { address = connection.address }
          return
        }
        await organizationStore.load()
        await linkStore.load()
        loaded = true
        enter()
        await cloudStore.load()
      }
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

  private var alerting: some View {
    connecting
      .onAppear {
        alerts.start { target in
          navigation.openAlerted(target, reduceMotion: reduceMotion)
        }
      }
      .onOpenURL { alerts.open($0) }
      .onChange(of: chatsOnScreen, initial: true) { _, shown in alerts.shown = shown }
      .onChange(of: navigation.paths) { old, _ in
        let seen = navigation.chatsOnScreen(in: old, wide: wide, project: project(of:))
        for chat in old.all.compactMap({ old.keptChat(of: $0, projectTabs: navigation.projectTabs) })
        where !seen.contains(chat) {
          letGo(chat)
        }
      }
  }

  private var followingScreens: some View {
    alerting
      .onChange(of: isTasksScreenVisible, initial: true) { _, visible in
        gateways.setTasksVisible(visible)
      }
      .onChange(of: navigation.sidebarOpen) { _, open in
        if open { gateways.refreshTaskCounts() }
      }
      .onChange(of: navigation.paths.active.last) { _, top in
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
        navigation.prune(removing: affected)
        gateways.noteScopeChange()
      }
  }

  // MARK: - Shell Composition

  @ViewBuilder
  private func shellContent(for activeShell: AppShellKind, size: CGSize) -> some View {
    switch activeShell {
    case .workspace(let upright):
      let resolved =
        navigation.columns(for: navigation.paths, wide: true, project: project(of:))
        ?? WorkspaceColumns([], project: project(of:))
      workspaceShell(resolved, width: size.width, upright: upright)

    case .closedDuo:
      NessaSideDrawer(
        isOpen: sidebarOpenBinding,
        edgeDragEnabled: navigation.paths.active.isEmpty
      ) {
        sidebarPane()
      } content: {
        NessaClosedDuoShell(showsSideBar: navigation.paths.active.isEmpty && !needsPairing) {
          tabStacks
        } sideBar: {
          closedDuoRail
        }
      }

    case .phone:
      NessaSideDrawer(
        isOpen: sidebarOpenBinding,
        edgeDragEnabled: navigation.paths.active.isEmpty
      ) {
        sidebarPane()
      } content: {
        NessaPhoneShell(showsBottomBar: navigation.paths.active.isEmpty && !needsPairing) {
          tabStacks
        } bottomBar: {
          NessaBottomBar(
            items: bottomBarItems,
            selection: tabSelectionBinding,
            onNew: startNewChat
          )
        }
      }
    }
  }

  private var bottomBarItems: [NessaBottomBar<NessaHomeTab>.Item] {
    let waitingCount = gateways.agentsGlance.count(.needsYou)
    return NessaHomeTab.allCases.map { tab in
      NessaBottomBar<NessaHomeTab>.Item(
        id: tab,
        title: tab.title,
        icon: tab.icon,
        badgeCount: tab == .today ? waitingCount : 0
      )
    }
  }

  private var closedDuoRail: some View {
    VStack(spacing: NessaSpacing.sm) {
      ForEach(NessaHomeTab.allCases, id: \.self) { tab in
        NessaIconButton(
          tab.icon,
          variant: navigation.paths.tab == tab ? .selected : .quiet,
          accessibilityLabel: tab.title
        ) {
          navigation.selectTab(tab, reduceMotion: reduceMotion)
        }
      }
      Spacer(minLength: 0)
      NessaIconButton(
        .compose,
        variant: .filled,
        accessibilityLabel: "New chat",
        action: startNewChat
      )
    }
  }

  @ViewBuilder
  private func workspaceShell(
    _ columns: WorkspaceColumns, width: CGFloat, upright: Bool
  ) -> some View {
    let beside = !upright && navigation.sidebarBeside
    let reveal =
      beside
      ? []
      : [
        WorkAction("Show sidebar", icon: .sidebar) {
          navigation.openSidebar(
            wide: true, sidebarFits: !upright, reduceMotion: reduceMotion
          )
        }
      ]
    let back = { (path: [NessaRoute]?) -> [WorkAction] in
      guard let path else { return [] }
      return [WorkAction("Back", icon: .chevronLeft) { navigation.navigate(to: path) }]
    }
    let hasList = !columns.list.isEmpty
    let activeProject: GatewayItem<NessaChannel>? = {
      if case .projectThreads(let item) = columns.list.last { return item }
      return nil
    }()

    if let activeProject {
      NessaWorkspaceShell(
        width: width,
        upright: upright,
        sidebarShown: beside,
        sidebarDrawerOpen: sidebarOpenBinding,
        listShown: hasList,
        detailExpanded: navigation.detailExpanded
      ) {
        sidebarPane(
          onHide: upright
            ? nil
            : { navigation.hideSidebarBeside(reduceMotion: reduceMotion) }
        )
      } list: {
        workspaceListColumn(columns, reveal: reveal, back: back)
      } detail: {
        workspaceDetailColumn(
          columns, hasList: hasList, reveal: reveal, back: back, activeProject: activeProject
        )
      } sideIcons: {
        workspaceSideIcons(for: activeProject)
      }
    } else {
      NessaWorkspaceShell(
        width: width,
        upright: upright,
        sidebarShown: beside,
        sidebarDrawerOpen: sidebarOpenBinding,
        listShown: hasList,
        detailExpanded: navigation.detailExpanded
      ) {
        sidebarPane(
          onHide: upright
            ? nil
            : { navigation.hideSidebarBeside(reduceMotion: reduceMotion) }
        )
      } list: {
        workspaceListColumn(columns, reveal: reveal, back: back)
      } detail: {
        workspaceDetailColumn(
          columns, hasList: hasList, reveal: reveal, back: back, activeProject: nil
        )
      }
    }
  }

  @ViewBuilder
  private func workspaceListColumn(
    _ columns: WorkspaceColumns,
    reveal: [WorkAction],
    back: ([NessaRoute]?) -> [WorkAction]
  ) -> some View {
    if let list = columns.list.last {
      column(.list, actions: reveal + back(columns.listBack)) {
        destination(for: list, in: navigation.paths.tab, after: columns.list, shown: columns.detail)
          .onDisappear { left(list) }
          .id(list)
      }
    }
  }

  @ViewBuilder
  private func workspaceDetailColumn(
    _ columns: WorkspaceColumns,
    hasList: Bool,
    reveal: [WorkAction],
    back: ([NessaRoute]?) -> [WorkAction],
    activeProject: GatewayItem<NessaChannel>?
  ) -> some View {
    if let detail = columns.detail {
      column(.detail, actions: (hasList ? [] : reveal) + back(columns.detailBack)) {
        destination(for: detail, in: navigation.paths.tab)
          .onDisappear { left(detail) }
          .id(detail)
      }
    } else if let activeProject {
      let placeTab = navigation.activeProjectTab(for: activeProject.id)
      column(.detail, actions: []) {
        NessaEmptyPlace(
          icon: placeTab.icon,
          title: placeTab.emptyPlaceTitle
        )
        .background(NessaColor.ground)
      }
    } else {
      column(.detail, actions: hasList ? [] : reveal) {
        tabRoot(for: navigation.paths.tab)
      }
    }
  }

  @ViewBuilder
  private func workspaceSideIcons(for project: GatewayItem<NessaChannel>) -> some View {
    if let owner = gateways.destination(for: project.gateway) {
      let work = dependencies.work(for: owner.store)
      let repo = GitHubReads.Project(gateway: owner.gateway, id: project.value.channelId)
      let tabs = ProjectPageTab.workspaceSideTabs(
        work: work, linked: GitHubReads.shared.linked(repo)
      )
      let items = tabs.map { NessaSideIconItem(id: $0, title: $0.title, icon: $0.icon) }
      NessaSideIcons(
        items: items,
        selection: Binding(
          get: { ProjectPageTab.shown(navigation.activeProjectTab(for: project.id), of: tabs) },
          set: { navigation.setProjectTab($0, for: project.id) }
        )
      ) {
        NessaIconButton(
          .split,
          variant: navigation.detailExpanded ? .selected : .quiet,
          accessibilityLabel: navigation.detailExpanded ? "Collapse detail" : "Expand detail"
        ) {
          navigation.toggleDetailExpanded(reduceMotion: reduceMotion)
        }
      }
    }
  }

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
          : nil
      )
      .environment(\.columnActions, actions)
  }

  // MARK: - Four Tab Stacks (Phone & Closed Duo)

  private var todayShown: Bool { navigation.paths.tab == .today || needsPairing }

  private var tabStacks: some View {
    ZStack {
      tabStack(tab: .today)
        .opacity(todayShown ? 1 : 0)
        .allowsHitTesting(todayShown)
        .accessibilityHidden(!todayShown)

      if !needsPairing {
        ForEach([NessaHomeTab.projects, .tasks, .artifacts], id: \.self) { tab in
          let isShown = navigation.paths.tab == tab
          tabStack(tab: tab)
            .opacity(isShown ? 1 : 0)
            .allowsHitTesting(isShown)
            .accessibilityHidden(!isShown)
        }
      }
    }
  }

  private func tabStack(tab: NessaHomeTab) -> some View {
    NavigationStack(path: pathBinding(for: tab)) {
      tabRoot(for: tab)
        .navigationDestination(for: NessaRoute.self) { route in
          destination(for: route, in: tab)
            .nessaChevronBackButton()
            .onDisappear { left(route) }
        }
    }
  }

  @ViewBuilder
  private func tabRoot(for tab: NessaHomeTab) -> some View {
    switch tab {
    case .today:
      if needsPairing {
        homeScreen(tab: .today)
      } else {
        TodayCoordinator(
          gateways: gateways,
          selectedChatID: columns?.detail?.conversationID,
          onOpenChat: { chatID in
            navigation.append(.chat(id: chatID, focusComposer: false), in: .today)
          },
          onOpenQuestion: { chatID in
            navigation.append(.decision(id: chatID, project: nil), in: .today)
          },
          onOpenSearch: { showingSearch = true }
        )
      }

    case .projects:
      ProjectsCoordinator(
        gateways: gateways,
        selectedProjectID: {
          if case .channel(let item) = columns?.detail { return item.id }
          if case .projectThreads(let item) = columns?.list.last { return item.id }
          return nil
        }(),
        selectedChatID: columns?.detail?.conversationID,
        onOpenProject: { project in
          navigation.append(.channel(project), in: .projects)
        },
        onOpenProjectChats: { project in
          navigation.append(.projectThreads(project), in: .projects)
        },
        onOpenChat: { chatID in
          navigation.append(.chat(id: chatID, focusComposer: false), in: .projects)
        },
        onOpenSearch: { showingSearch = true }
      )

    case .tasks:
      TasksCoordinator(
        gateways: gateways,
        selectedTaskID: columns?.detail?.taskID,
        onOpenTask: { navigation.append(.task($0), in: .tasks) }
      )

    case .artifacts:
      ArtifactsCoordinator(
        gateways: gateways,
        workForStore: { dependencies.work(for: $0) },
        selectedArtifactID: {
          if case .place(.artifact(let id, _), let gw) = columns?.detail {
            return GatewayItemID(gateway: gw, raw: id)
          }
          return nil
        }(),
        onOpenArtifact: { tile in
          navigation.append(
            .place(.artifact(tile.artifactID, chat: tile.chatID), on: tile.gateway),
            in: .artifacts
          )
        }
      )
    }
  }

  private func homeScreen(tab: NessaHomeTab) -> some View {
    NessaHomeView(
      gateways: gateways, composer: homeComposer, desktop: linkStore,
      organization: organizationStore,
      dictation: homeDictation,
      tab: .constant(tab),
      onMenu: showsSidebarBeside
        ? nil
        : {
          navigation.openSidebar(
            wide: wide, sidebarFits: shell.supportsSidebarBeside, reduceMotion: reduceMotion
          )
        },
      onPair: pair,
      onSignIn: signIn,
      onCompose: compose(at:),
      onOpenChat: { id, keyboardUp in
        navigation.paths.tab = .today
        navigation.navigate(
          to: [.chat(id: id, focusComposer: keyboardUp, inPlace: true)], in: .today
        )
      },
      onOpenProject: { project in
        navigation.paths.tab = .projects
        navigation.navigate(to: [.channel(project)], in: .projects)
      }
    )
  }

  // MARK: - Sidebar & Destinations

  private var activeTasks: (active: Int, action: () -> Void)? {
    guard gateways.tasksAvailable else { return nil }
    let counts = gateways.tasks.counts(projectID: nil, filter: gateways.shownFilter)
    return (
      counts[.active] ?? 0,
      {
        navigation.paths.tab = .tasks
        navigation.show(wide ? [.tasks(project: nil)] : [], reduceMotion: reduceMotion)
      }
    )
  }

  private func sidebarPane(onHide: (() -> Void)? = nil) -> some View {
    NessaSidebar(
      gateways: gateways,
      onDecisions: { navigation.show([.decisions], reduceMotion: reduceMotion) },
      onAgents: { navigation.show([.agents], reduceMotion: reduceMotion) },
      tasks: activeTasks,
      onChannel: { navigation.openChannel($0, reduceMotion: reduceMotion) },
      onOpenChat: { navigation.openChat($0, reduceMotion: reduceMotion) },
      canStartNewChat: homeComposer.canStart,
      onNewChat: startNewChat,
      onSettings: { navigation.show([.settings], reduceMotion: reduceMotion) },
      listsProjects: wide,
      onHide: onHide
    )
  }

  private func destination(
    for route: NessaRoute, in tab: NessaHomeTab, after base: [NessaRoute]? = nil,
    shown: NessaRoute? = nil
  ) -> some View {
    RouteDestinationView(
      route: route,
      tab: tab,
      base: base,
      shown: shown,
      isWideWorkspace: wide,
      dependencies: dependencies,
      gateways: gateways,
      linkStore: linkStore,
      cloudStore: cloudStore,
      organizationStore: organizationStore,
      outgoing: outgoing,
      reviews: reviews,
      alerts: alerts,
      navigation: navigation,
      canConnect: loaded || fixed,
      onEnter: { enter(asked: $0) },
      onConnect: connect,
      onConnectMac: connect(to:)
    )
  }

  // MARK: - Bindings & Helpers

  private var sidebarOpenBinding: Binding<Bool> {
    Binding(
      get: { navigation.sidebarOpen },
      set: { navigation.sidebarOpen = $0 }
    )
  }

  private var tabSelectionBinding: Binding<NessaHomeTab> {
    Binding(
      get: { navigation.paths.tab },
      set: { navigation.selectTab($0, reduceMotion: reduceMotion) }
    )
  }

  private func pathBinding(for tab: NessaHomeTab) -> Binding<[NessaRoute]> {
    Binding(
      get: { navigation.paths[tab] },
      set: { navigation.paths[tab] = $0 }
    )
  }

  private func project(of chat: GatewayItemID) -> GatewayItem<NessaChannel>? {
    guard let store = gateways.store(for: chat.gateway),
      let channel = store.conversations.first(where: { $0.id == chat.raw })?.channelId
    else { return nil }
    return gateways.projects.lazy.flatMap(\.channels)
      .first { $0.gateway == chat.gateway && $0.value.channelId == channel }
  }

  private func left(_ route: NessaRoute) {
    if let chat = navigation.paths.keptChat(of: route, projectTabs: navigation.projectTabs) {
      letGo(chat)
    }
  }

  private func letGo(_ chat: GatewayItemID) {
    guard !navigation.paths.holds(chat: chat, projectTabs: navigation.projectTabs) else { return }
    gateways.destination(for: chat.gateway)?.store.readerLeft(chat.raw)
  }

  // MARK: - Connection & Actions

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

  private func connect(to mac: CloudMac) {
    linkStore.reset()
    pairingMac = mac
    pairing = true
  }

  private func compose(at owner: GatewaysViewModel.Destination) {
    Task {
      if let id = await homeComposer.create(at: owner) {
        navigation.paths.tab = .today
        navigation.show([.chat(id: id, focusComposer: true, inPlace: true)], reduceMotion: reduceMotion)
      }
    }
  }

  private func startNewChat() {
    navigation.paths.tab = .today
    if let owner = homeComposer.sidebarNewChat() {
      compose(at: owner)
    } else {
      navigation.show([], reduceMotion: reduceMotion)
    }
  }
}
