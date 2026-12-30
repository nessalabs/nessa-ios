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
  @State private var navigation: AppNavigation
  @State private var chatMenus: ChatMenus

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
    let navigation = AppNavigation()
    _navigation = State(initialValue: navigation)
    _chatMenus = State(
      initialValue: ChatMenus(gateways: gateways) { navigation.leave(chat: $0) })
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

  private var todayQuestions: AppNavigation.TodayQuestions {
    let decisions = needsPairing ? [] : gateways.decisions
    return AppNavigation.TodayQuestions(
      waiting: decisions.filter { $0.permission != nil }.map(\.id),
      isRead: gateways.waitsAreRead,
      beside: wide && navigation.paths.tab == .today && navigation.paths.active.isEmpty)
  }

  private var activeAppearance: NessaAppearance {
    NessaAppearance(rawValue: appearanceRaw) ?? .system
  }

  private var needsPairing: Bool {
    !store.connected && !store.isConnecting && linkStore.current == nil
      && organizationStore.organization == nil
  }

  /// What went wrong on the current computer, or while a chat of another one was removed.
  private var connectionTrouble: Binding<String?> {
    Binding(
      get: { store.error ?? chatMenus.failure },
      set: { _ in
        store.error = nil
        chatMenus.failure = nil
      })
  }

  /// A task that couldn't be changed is said wherever the person has gone since, naming no page.
  private var taskTrouble: Binding<String?> {
    Binding(
      get: { gateways.taskError()?.message },
      set: { _ in
        if let trouble = gateways.taskError() { gateways.clearTaskError(for: trouble.gatewayID) }
      })
  }

  private var chatsOnScreen: Set<GatewayItemID> {
    navigation.chatsOnScreen(in: navigation.paths, wide: wide, project: project(of:))
  }

  var body: some View {
    followingScreens
      // No screen or sheet draws a scroll bar.
      .scrollIndicators(.hidden)
      .dynamicTypeSize(...DynamicTypeSize.accessibility2)
      .sensoryFeedback(.impact(weight: .light), trigger: navigation.paths.active) { old, new in
        new.count < old.count && Array(old.prefix(new.count)) == new
      }
      .onChange(of: navigation.paths.active) { old, new in
        if NessaRoute.dismissesKeyboard(from: old, to: new) { NessaKeyboard.dismiss() }
        navigation.pruneProjectTabs(left: old)
      }
  }

  // MARK: - Lifecycle Chains

  /// What a sheet covers stays where it is while someone types in the sheet.
  private var keyboardEdgesUnderSheet: Edge.Set {
    navigation.newChat != nil || showingSearch ? .bottom : []
  }

  private var rootShell: some View {
    ShellChooser(shell: $shell, windowSize: $windowSize) { activeShell, fullSize in
      shellContent(for: activeShell, size: fullSize)
    }
    .ignoresSafeArea(.keyboard, edges: keyboardEdgesUnderSheet)
    .preferredColorScheme(activeAppearance.colorScheme)
    .tint(NessaColor.ink)
    .environment(chatMenus)
    .chatRemovalAlert($chatMenus.asking, in: gateways) { ask in
      Task { await chatMenus.perform(ask) }
    }
    .sheet(isPresented: $showingSearch) {
      SearchCoordinator(
        gateways: gateways,
        onOpenChat: { chatID in
          showingSearch = false
          navigation.openChat(chatID, reduceMotion: reduceMotion)
        },
        onClose: { showingSearch = false }
      )
    }
    .sheet(item: $navigation.newChat) { request in
      if let owner = gateways.destination(for: request.gateway) {
        NewChatScreen(
          context: newChatContext(at: owner),
          gateway: Binding(
            get: { navigation.newChat?.gateway ?? request.gateway },
            set: { navigation.newChat?.gateway = $0 }),
          project: request.project, draft: request.draft,
          writesAtOnce: shell == .phone,
          onStarted: openStarted
        )
        .presentationBackground(NessaColor.sheet)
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
      .presentationBackground(NessaColor.ground)
    }
    .sheet(isPresented: $signingIn) {
      OrganizationSignInView(store: organizationStore)
        .presentationBackground(NessaColor.ground)
    }
    .trouble("Nessa connection", connectionTrouble)
    .trouble("Tasks", taskTrouble)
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
          showingSearch = false
          navigation.openAlerted(target, reduceMotion: reduceMotion)
        }
      }
      .onOpenURL { alerts.open($0) }
      .onChange(of: chatsOnScreen, initial: true) { _, shown in alerts.shown = shown }
      .onChange(of: navigation.paths) { old, new in
        if !wide { PageTabs.left(old.all, for: new.all) }
        let seen = navigation.chatsOnScreen(in: old, wide: wide, project: project(of:))
        for chat in old.all.compactMap({ old.keptChat(of: $0, projectTabs: navigation.projectTabs) })
        where !seen.contains(chat) {
          letGo(chat)
        }
      }
  }

  private var followingScreens: some View {
    alerting
      .onChange(of: navigation.showsTasks(beside: columns), initial: true) { _, visible in
        gateways.setTasksVisible(visible)
      }
      // Not onChange: SwiftUI leaves out its last call when the value changes several times in
      // one frame, as it does while a computer's questions are read.
      .task(id: todayQuestions) { navigation.settleTodayQuestion(for: todayQuestions) }
      .onChange(of: columns?.detail == nil) { _, closed in
        if closed { navigation.detailExpanded = false }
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
      .onChange(of: scenePhase) { _, phase in
        guard phase != .inactive else { return }
        Task { await PageTabs.moved(toBackground: phase == .background) }
      }
      .onChange(of: gateways.gatewayScopeRevisions) { oldScopes, newScopes in
        let affected = GatewaysViewModel.affectedGateways(from: oldScopes, to: newScopes)
        navigation.prune(removing: affected)
        PageTabs.drop(affected)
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

  private func workspaceShell(
    _ columns: WorkspaceColumns, width: CGFloat, upright: Bool
  ) -> some View {
    let beside = !upright && navigation.sidebarBeside && !columns.fillsWindow
    // Pairing stands where nothing is open: Settings lead to signing in, too.
    let pairs = needsPairing && columns.detail == nil
    let hasList = !pairs && (columns.showsRoot || !columns.list.isEmpty)
    let expanded = navigation.detailExpanded && columns.detail != nil
    let reveal =
      beside || columns.fillsWindow
      ? []
      : [
        NessaAction("Show sidebar", icon: .sidebar) {
          navigation.openSidebar(wide: true, sidebarFits: !upright, reduceMotion: reduceMotion)
        }
      ]
    // Whatever stands furthest left holds the way to the sidebar.
    let listFirst = hasList && !expanded
    return NessaWorkspaceShell(
      width: width,
      upright: upright,
      sidebarShown: beside,
      sidebarDrawerOpen: sidebarOpenBinding,
      listShown: hasList,
      listRoom: pairs ? .narrow : columns.listRoom,
      detailExpanded: expanded
    ) {
      workspaceSidebar(
        project: columns.project,
        onHide: upright ? nil : { navigation.hideSidebarBeside(reduceMotion: reduceMotion) })
    } list: {
      if columns.showsRoot {
        column(.list, NessaColumnChrome(leading: reveal)) {
          tabRoot(for: navigation.paths.tab)
            .safeAreaInset(edge: .bottom, spacing: 0) { connectionNotice }
        }
      } else if let list = columns.list.last {
        column(.list, NessaColumnChrome(leading: reveal + back(to: columns.listBack))) {
          destination(
            for: list, in: navigation.paths.tab, after: columns.list, shown: columns.detail
          )
          .onDisappear { left(list) }
          .id(list)
        }
      }
    } detail: {
      let chrome = NessaColumnChrome(
        leading: (listFirst || expanded ? [] : reveal)
          + back(to: columns.detailBack),
        places: columns.fillsWindow || pairs ? [] : railPlaces(of: columns),
        end: columns.fillsWindow || !hasList || columns.detail == nil ? [] : [expand],
        wide: expanded)
      if pairs {
        column(.detail, chrome) { homeScreen(tab: .today) }
      } else if let detail = columns.detail {
        column(.detail, chrome) {
          destination(for: detail, in: navigation.paths.tab, after: columns.detailBase)
            .onDisappear { left(detail) }
            .id(detail)
        }
      } else {
        column(.detail, chrome) {
          let empty = emptyPlace(columns)
          NessaDetailColumn {
            EmptyView()
          } content: {
            NessaEmptyPlace(icon: empty.icon, title: empty.title)
          }
        }
      }
    }
  }

  private func back(to path: [NessaRoute]?) -> [NessaAction] {
    guard let path else { return [] }
    return [NessaAction("Back", icon: .chevronLeft) { navigation.navigate(to: path) }]
  }

  private var expand: NessaAction {
    let expanded = navigation.detailExpanded
    return NessaAction(expanded ? "Collapse" : "Expand", icon: expanded ? .collapse : .expand) {
      navigation.toggleDetailExpanded(reduceMotion: reduceMotion)
    }
  }

  /// What the right column says while nothing is open from the list beside it.
  private func emptyPlace(_ columns: WorkspaceColumns) -> (icon: NessaIconName, title: String) {
    if case .projectThreads(let item) = columns.list.last {
      let place = navigation.activeProjectTab(for: item.id)
      return (place.icon, place.emptyPlaceTitle)
    }
    return switch navigation.paths.tab {
    case .today: (.chat, "Open a chat")
    case .projects: (.folder, "Open a project")
    case .tasks: (.tasks, "Open a task")
    case .artifacts: (.artifact, "Open an artifact")
    }
  }

  /// The places of the project the opened thing belongs to. One is lit only where the list
  /// beside the thing is in it.
  private func railPlaces(of columns: WorkspaceColumns) -> [NessaAction] {
    let listed = columns.project
    guard let item = listed ?? columns.detail.flatMap(project(ofRoute:)),
      item.value.channelId != NessaChannel.defaultID,
      let owner = gateways.destination(for: item.gateway)
    else { return [] }
    let tabs = ProjectPageTab.workspaceSideTabs(
      work: dependencies.work(for: owner.store),
      linked: GitHubReads.shared.linked(
        GitHubReads.Project(gateway: owner.gateway, id: item.value.channelId)))
    let lit =
      listed == nil
      ? nil : ProjectPageTab.shown(navigation.activeProjectTab(for: item.id), of: tabs)
    return tabs.map { tab in
      NessaAction(tab.title, icon: tab.icon, chosen: tab == lit) {
        navigation.openPlace(tab, of: item, reduceMotion: reduceMotion)
      }
    }
  }

  private func column<Screen: View>(
    _ placement: NessaScreenPlacement, _ chrome: NessaColumnChrome,
    @ViewBuilder screen: () -> Screen
  ) -> some View {
    // A stack keeps its own keyboard inset, whatever the shell around it ignores.
    NavigationStack { screen().ignoresSafeArea(.keyboard, edges: keyboardEdgesUnderSheet) }
      .environment(\.nessaScreenPlacement, placement)
      .environment(\.nessaColumnChrome, chrome)
  }

  private func workspaceSidebar(project: GatewayItem<NessaChannel>?, onHide: (() -> Void)?) -> some View {
    let projects = gateways.projects
    let activity = gateways.projectActivity(on: projects)
    let values = WorkspaceSidebarValues(
      questions: gateways.agentsGlance.count(.needsYou),
      groups: projects.enumerated().map { index, group in
        WorkspaceSidebarValues.Group(
          id: group.computer?.gatewayID.rawValue ?? "\(index)",
          title: group.headed ? group.computer?.label : nil,
          projects: group.channels.map {
            WorkspaceSidebarValues.Project(
              id: $0.id, name: $0.value.name, asks: activity[$0.id]?.waiting == true)
          })
      },
      loose: gateways.gatewaysWithLooseChats.map {
        WorkspaceSidebarValues.Loose(
          id: $0, title: gateways.showsComputerLabels ? gateways.label(for: $0) : nil)
      },
      canStart: homeComposer.canStart || gateways.showsComputerSwitcher,
      place: WorkspaceSidebarValues.place(tab: navigation.paths.tab, project: project))
    let actions = WorkspaceSidebarActions(
      open: open(place:), newChat: startNewChat,
      settings: { navigation.openSettings(reduceMotion: reduceMotion) }, hide: onHide)
    return WorkspaceSidebar(values: values, actions: actions) {
      if gateways.showsComputerSwitcher {
        ComputerFilterMenu(gateways: gateways, font: NessaType.pageTitle)
      } else {
        Text("Nessa").nessaFont(.tabTitle).foregroundStyle(NessaColor.ink).lineLimit(1)
          .accessibilityAddTraits(.isHeader)
      }
    }
  }

  private func open(place: WorkspaceSidebarValues.Place) {
    switch place {
    case .tab(let tab):
      navigation.closeSidebar(reduceMotion: reduceMotion)
      navigation.selectTab(tab, reduceMotion: reduceMotion)
    case .project(let id):
      guard let item = gateways.projects.lazy.flatMap(\.channels).first(where: { $0.id == id })
      else { return }
      navigation.openProject(item, reduceMotion: reduceMotion)
    case .loose(let gateway):
      // Chats in no project open like a project's.
      navigation.openProject(
        GatewayItem(gateway: gateway, rawID: NessaChannel.defaultID, value: .noProject),
        reduceMotion: reduceMotion)
    }
  }

  // MARK: - Four Tab Stacks (Phone & Closed Duo)

  /// Pairing is Today's page, and stands in for every tab until something is opened.
  private var pairsAlone: Bool { needsPairing && navigation.paths.active.isEmpty }
  private var todayShown: Bool { navigation.paths.tab == .today || pairsAlone }

  private var tabStacks: some View {
    ZStack {
      tabStack(tab: .today)
        .opacity(todayShown ? 1 : 0)
        .allowsHitTesting(todayShown)
        .accessibilityHidden(!todayShown)

      if !pairsAlone {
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

  /// Every tab leads to the sidebar, which a swipe from the edge opens too.
  private var menu: NessaAction {
    NessaAction("Show sidebar", icon: .sidebar) {
      navigation.openSidebar(wide: false, sidebarFits: false, reduceMotion: reduceMotion)
    }
  }

  private func tabStack(tab: NessaHomeTab) -> some View {
    NavigationStack(path: pathBinding(for: tab)) {
      tabRoot(for: tab)
        .safeAreaInset(edge: .bottom, spacing: 0) { if !needsPairing { overBottomBar } }
        .environment(\.nessaColumnChrome, NessaColumnChrome(leading: needsPairing ? [] : [menu]))
        .navigationDestination(for: NessaRoute.self) { route in
          destination(for: route, in: tab)
            .environment(\.nessaPushed, true)
            .nessaChevronBackButton()
            .onDisappear { left(route) }
        }
    }
  }

  /// A lost connection, and the room the phone's bottom bar takes of what ends under it.
  private var overBottomBar: some View {
    VStack(spacing: 0) {
      connectionNotice
      Color.clear
        .frame(height: shell == .phone ? NessaMetrics.phone.bottomBarHeight : 0)
        .allowsHitTesting(false)
    }
  }

  private var connectionNotice: some View {
    ConnectionStatusBanner(
      store: store, desktop: linkStore.current, organization: organizationStore.organization
    )
    .padding(.bottom, NessaSpacing.xs)
  }

  /// On an opened Duo what opens from a tab's own page replaces what was open beside it.
  private var rootBase: [NessaRoute]? { wide ? [] : nil }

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
          questionsBeside: wide,
          shownQuestionID: navigation.asked(in: columns?.detail),
          onOpenChat: { chatID in
            navigation.append(.chat(id: chatID, focusComposer: false), in: .today, after: rootBase)
          },
          onOpenQuestion: { chatID in
            navigation.append(.decision(id: chatID, project: nil), in: .today, after: rootBase)
          },
          onOpenSearch: { showingSearch = true },
          onOpenSettings: wide ? nil : { navigation.openSettings(reduceMotion: reduceMotion) }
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
          if wide {
            navigation.openProject(project, reduceMotion: reduceMotion)
          } else {
            navigation.append(.channel(project), in: .projects)
          }
        },
        onOpenProjectChats: { project in
          navigation.openThreads(of: project, in: .projects, after: rootBase)
        },
        onOpenChat: { chatID in
          navigation.append(.chat(id: chatID, focusComposer: false), in: .projects, after: rootBase)
        },
        onOpenSearch: { showingSearch = true }
      )

    case .tasks:
      TasksCoordinator(
        gateways: gateways,
        selectedTaskID: columns?.detail?.taskID,
        onOpenTask: { navigation.append(.task($0), in: .tasks, after: rootBase) }
      )

    case .artifacts:
      ArtifactsCoordinator(
        gateways: gateways,
        workForStore: { dependencies.work(for: $0) },
        isShown: navigation.paths.tab == .artifacts,
        selectedArtifactID: {
          if case .place(.artifact(let id, _), let gw) = columns?.detail {
            return GatewayItemID(gateway: gw, raw: id)
          }
          return nil
        }(),
        onOpenArtifact: { tile in
          navigation.append(
            .place(.artifact(tile.artifactID, chat: tile.chatID), on: tile.gateway),
            in: .artifacts, after: rootBase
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
        navigation.show([], reduceMotion: reduceMotion)
      }
    )
  }

  private func sidebarPane() -> some View {
    NessaSidebar(
      gateways: gateways,
      onDecisions: { navigation.show([.decisions], reduceMotion: reduceMotion) },
      onAgents: { navigation.show([.agents], reduceMotion: reduceMotion) },
      tasks: activeTasks,
      onChannel: { navigation.openChannel($0, reduceMotion: reduceMotion) },
      onOpenChat: { navigation.openChat($0, reduceMotion: reduceMotion) },
      canStartNewChat: homeComposer.canStart,
      onNewChat: startNewChat,
      onSettings: { navigation.openSettings(reduceMotion: reduceMotion) }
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

  /// The project an opened thing belongs to; nil for what is in none.
  private func project(ofRoute route: NessaRoute) -> GatewayItem<NessaChannel>? {
    func named(_ id: String?, on gateway: GatewayID) -> GatewayItem<NessaChannel>? {
      guard let id else { return nil }
      return gateways.projects.lazy.flatMap(\.channels)
        .first { $0.gateway == gateway && $0.value.channelId == id }
    }
    switch route {
    case .channel(let item), .projectThreads(let item): return item
    case .chat(let id, _, _), .decision(let id, _): return project(of: id)
    case .task(let id): return named(gateways.tasks(for: id.gateway)?.task(id.raw)?.projectID, on: id.gateway)
    case .place(let place, let gateway):
      switch place {
      case .changes(let chat), .changeGuide(let chat), .changedFile(let chat, _),
        .changeNotes(let chat):
        return project(of: GatewayItemID(gateway: gateway, raw: chat))
      case .artifact(_, let chat):
        return chat.flatMap { project(of: GatewayItemID(gateway: gateway, raw: $0)) }
      case .file(let id, _, _), .page(let id, _): return named(id, on: gateway)
      case .pull(_, let id), .issue(_, let id), .newIssue(_, let id), .handoff(_, let id),
        .newChat(let id, _):
        return named(id, on: gateway)
      case .pullFiles, .pullFile, .terminal: return nil
      }
    default: return nil
    }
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

  /// The New chat sheet, on the clear computer or the current one, in the project that is open.
  private func startNewChat() {
    let owner = homeComposer.destination ?? gateways.currentDestination
    var project: String?
    if case .projectThreads(let item) = (columns?.list ?? navigation.paths.active).last,
      item.gateway == owner.gateway, item.value.channelId != NessaChannel.defaultID
    {
      project = item.value.channelId
    }
    navigation.newChat = NewChatRequest(gateway: owner.gateway, project: project)
    navigation.closeSidebar(reduceMotion: reduceMotion)
  }

  private func newChatContext(at owner: GatewaysViewModel.Destination) -> WorkContext {
    WorkContext(
      gateway: owner.gateway, store: owner.store, work: dependencies.work(for: owner.store),
      outgoing: outgoing, entry: owner.entry, reviews: reviews,
      makeDictation: dependencies.makeDictationViewModel,
      open: { _ in }, replace: { _ in }, openChat: { _ in },
      close: { navigation.newChat = nil },
      computers: { gateways.computers },
      on: { gateways.destination(for: $0).map(newChatContext(at:)) })
  }

  /// Opens a chat just started, beside its project's other chats on an opened Duo.
  private func openStarted(_ chat: GatewayItemID, in project: NessaChannel?) {
    navigation.newChat = nil
    if let owner = gateways.destination(for: chat.gateway) { homeComposer.target.noteSucceeded(on: owner) }
    navigation.openStarted(
      chat,
      in: project.map { GatewayItem(gateway: chat.gateway, rawID: $0.id, value: $0) },
      wide: wide, reduceMotion: reduceMotion)
  }
}

extension View {
  /// Says what went wrong once, until it is read.
  fileprivate func trouble(_ title: String, _ words: Binding<String?>) -> some View {
    alert(
      title,
      isPresented: Binding(
        get: { words.wrappedValue != nil }, set: { if !$0 { words.wrappedValue = nil } }),
      presenting: words.wrappedValue
    ) { _ in
      Button("OK") {}
    } message: {
      Text($0)
    }
  }
}
