import NessaDesignSystem
import Observation
import SwiftUI

/// What the New chat sheet starts from.
struct NewChatRequest: Identifiable, Equatable {
  let id = UUID()
  /// The computer the chat runs on, as chosen in the sheet.
  var gateway: GatewayID
  var project: String?
  var draft: String?
}

/// Owns all in-memory navigation state across the four top-level tabs, project place tabs,
/// per-place memory, sidebar visibility, and Duo detail expansion.
@MainActor @Observable final class AppNavigation {
  var paths = HomePaths()
  /// The active place tab for each open project page; absent projects default to `.threads`.
  var projectTabs: [GatewayItemID: ProjectPageTab] = [:]
  /// The decision a pager moved on to by itself, and the one it was opened at.
  var paged: (from: GatewayItemID, to: GatewayItemID)?
  /// The message a link just followed asks for, until its chat has looked for it.
  var sought: SoughtMessage?
  /// The question an opened Duo shows beside Today's own page.
  private(set) var todayQuestion: GatewayItemID?
  /// What waited when that was last settled.
  @ObservationIgnored private var todaySettled = TodayQuestions(
    waiting: [], isRead: false, beside: false)
  /// Whether the slide-over sidebar drawer is uncovered (phone / closed Duo / upright Duo).
  var sidebarOpen = false
  /// Whether the docked sidebar is shown beside the columns on a landscape workspace.
  var sidebarBeside = true
  /// Whether the Duo detail column is expanded to cover sidebar and list.
  var detailExpanded = false
  /// The chat being put together in the New chat sheet, whichever screen asked for it.
  var newChat: NewChatRequest?

  func activeProjectTab(for projectID: GatewayItemID) -> ProjectPageTab {
    projectTabs[projectID] ?? .threads
  }

  func setProjectTab(_ tab: ProjectPageTab, for projectID: GatewayItemID) {
    guard projectTabs[projectID] != tab else { return }
    projectTabs[projectID] = tab
  }

  /// Opens one place of a project on an opened Duo, as it was left there. What was open from
  /// another place goes, so the place shows its own thing or its empty state.
  func openPlace(_ tab: ProjectPageTab, of project: GatewayItem<NessaChannel>, reduceMotion: Bool)
  {
    setProjectTab(tab, for: project.id)
    show([.projectThreads(project)], in: .projects, reduceMotion: reduceMotion)
  }

  /// Opens a project's chats on top of `base`.
  func openThreads(
    of project: GatewayItem<NessaChannel>, in tab: NessaHomeTab, after base: [NessaRoute]? = nil
  ) {
    setProjectTab(.threads, for: project.id)
    let path = base ?? paths[tab]
    let open = path.lastIndex {
      if case .projectThreads(let item) = $0 { item.id == project.id } else { false }
    }
    if let open {
      navigate(to: Array(path[...open]), in: tab)
    } else {
      append(.projectThreads(project), in: tab, after: base)
    }
  }

  /// Opens a project on an opened Duo at its coordinator, whatever was open there before.
  func openProject(_ project: GatewayItem<NessaChannel>, reduceMotion: Bool) {
    paths.remember(nil, for: project.id, tab: .threads)
    openPlace(.threads, of: project, reduceMotion: reduceMotion)
  }

  func columns(
    for paths: HomePaths,
    wide: Bool,
    project: (GatewayItemID) -> GatewayItem<NessaChannel>?
  ) -> WorkspaceColumns? {
    guard wide else { return nil }
    return WorkspaceColumns(
      paths.active,
      rooted: paths.tab != .projects || paths.active.isEmpty,
      opensAt: paths.tab == .today
        ? todayQuestion.map { .decision(id: $0, project: nil) } : nil,
      projectTab: { [projectTabs] in projectTabs[$0] ?? .threads },
      remembered: { paths.remembered(for: $0, tab: $1) },
      project: project
    )
  }

  func chatsOnScreen(
    in paths: HomePaths,
    wide: Bool,
    project: (GatewayItemID) -> GatewayItem<NessaChannel>?
  ) -> Set<GatewayItemID> {
    let resolved = columns(for: paths, wide: wide, project: project)
    return Set(
      [paths.active.last, resolved?.detail]
        .compactMap(\.self)
        .compactMap(paths.shownChat(of:))
    )
  }

  /// The decision currently open beside a list.
  func asked(in shown: NessaRoute?) -> GatewayItemID? {
    guard case .decision(let id, _) = shown else { return nil }
    return paged?.from == id ? paged?.to : id
  }

  /// What waits on Today, and whether one question is read beside its own page.
  struct TodayQuestions: Equatable {
    /// Every chat whose question can be read, first to last.
    var waiting: [GatewayItemID]
    /// Whether all that waits is read, as far as it can be.
    var isRead: Bool
    var beside: Bool
  }

  /// Opens the first question once all that waits is read, so none flashes by before it. Keeps
  /// it beside Today while it waits, whatever arrives before it, and moves to the one after it
  /// once it is gone. Steps between two calls may be left out, but the last state has to arrive.
  func settleTodayQuestion(for new: TodayQuestions) {
    let old = todaySettled
    todaySettled = new
    let read = asked(in: todayQuestion.map { .decision(id: $0, project: nil) })
    guard let read else {
      todayQuestion = new.isRead ? new.waiting.first : nil
      return
    }
    // The pager open there moved on by itself.
    if old.beside, new.beside, new.waiting.contains(read) { return }
    if let todayQuestion, new.waiting.contains(todayQuestion) { return }
    guard !new.waiting.contains(read) else {
      todayQuestion = read
      return
    }
    todayQuestion =
      DecisionPager.next(
        after: read, in: old.waiting.filter { $0 == read || new.waiting.contains($0) })
      ?? new.waiting.first
  }

  /// Selects a bottom/rail tab: reselecting the active tab pops back to its root; switching
  /// preserves each tab's stack and dismisses the keyboard.
  func selectTab(_ next: NessaHomeTab, reduceMotion: Bool) {
    if next == paths.tab {
      if !paths[next].isEmpty { paths[next] = [] }
    } else {
      switchTab(to: next, reduceMotion: reduceMotion)
    }
  }

  /// Switches to another top-level tab, preserving each tab's stack.
  func switchTab(to next: NessaHomeTab, reduceMotion: Bool) {
    guard next != paths.tab else { return }
    NessaKeyboard.dismiss()
    detailExpanded = false
    withAnimation(reduceMotion ? nil : NessaMotion.standard()) {
      paths.tab = next
    }
  }

  /// Opens `route`. From an opened Duo's list, `base` is the path up to that list, and `route`
  /// replaces what was open beside it while recording per-place memory for project places.
  func append(_ route: NessaRoute, in tab: NessaHomeTab, after base: [NessaRoute]? = nil) {
    let anchor = base ?? paths[tab]
    if case .projectThreads(let project) = anchor.last {
      let placeTab = activeProjectTab(for: project.id)
      paths.remember(route, for: project.id, tab: placeTab)
    }
    if let base {
      navigate(to: base + [route], in: tab)
    } else {
      paths[tab].append(route)
    }
  }

  /// Shows `next` where `route` is on top, without a slide.
  func replace(_ route: NessaRoute, with next: NessaRoute, in tab: NessaHomeTab) {
    var still = Transaction()
    still.disablesAnimations = true
    withTransaction(still) {
      remember(next, insteadOf: route, in: tab)
      paths.replaceTop(route, with: next, in: tab)
    }
  }

  /// A project's place opens at `next` where it would have opened at `route`, also while `route`
  /// is shown only because the place remembered it.
  private func remember(_ next: NessaRoute?, insteadOf route: NessaRoute, in tab: NessaHomeTab) {
    for case .projectThreads(let project) in paths[tab].suffix(2) {
      let place = activeProjectTab(for: project.id)
      if paths.remembered(for: project.id, tab: place) == route {
        paths.remember(next, for: project.id, tab: place)
      }
    }
  }

  /// Turns a project's page on a phone to another of its places; nil is its coordinator. Back
  /// still leads to where the project was opened from.
  func turn(
    _ route: NessaRoute, to place: ProjectPageTab?, of project: GatewayItem<NessaChannel>,
    in tab: NessaHomeTab
  ) {
    if let place { setProjectTab(place, for: project.id) }
    let next = place == nil ? NessaRoute.channel(project) : .projectThreads(project)
    if next != route { replace(route, with: next, in: tab) }
  }

  /// Leaves `route` for good: its place no longer opens at it.
  func close(_ route: NessaRoute, in tab: NessaHomeTab) {
    remember(nil, insteadOf: route, in: tab)
    detailExpanded = false
    paths.replaceTop(route, with: nil, in: tab)
  }

  /// Leaves the chat `id` wherever a tab shows it or a project's place would open at it.
  func leave(chat id: GatewayItemID) {
    var left = paths
    left.leave(chat: id)
    guard left != paths else { return }
    if left.active != paths.active { detailExpanded = false }
    paths = left
  }

  /// Tasks are followed while the Tasks tab's own page shows, alone or beside something open,
  /// or one task does.
  func showsTasks(beside columns: WorkspaceColumns?) -> Bool {
    if paths.tab == .tasks, paths.active.isEmpty || columns?.showsRoot == true { return true }
    return [paths.active, columns?.list ?? []].contains { $0.last?.taskID != nil }
  }

  /// Moves the stack to `routes`, disabling animations only for in-place chat creation.
  func navigate(to routes: [NessaRoute], in tab: NessaHomeTab? = nil) {
    let target = tab ?? paths.tab
    withTransaction(NessaRoute.transaction(from: paths[target], to: routes)) {
      paths[target] = routes
    }
  }

  /// Opens what the sidebar picked in place of whatever was open, as the sidebar closes.
  func show(_ routes: [NessaRoute], in tab: NessaHomeTab? = nil, reduceMotion: Bool) {
    detailExpanded = false
    let target = tab ?? paths.tab
    // One step: a tab switched to first would flash its own list before what was picked.
    withTransaction(NessaRoute.transaction(from: paths[target], to: routes)) {
      var next = paths
      next.tab = target
      next[target] = routes
      paths = next
    }
    closeSidebar(reduceMotion: reduceMotion)
  }

  /// Opens Settings over what is open, which Back leads to again.
  func openSettings(reduceMotion: Bool) {
    show(Array(paths.active.prefix { $0 != .settings }) + [.settings], reduceMotion: reduceMotion)
  }

  func openChannel(_ channel: GatewayItem<NessaChannel>, reduceMotion: Bool) {
    show([.channel(channel)], in: .projects, reduceMotion: reduceMotion)
  }

  /// Opens a chat just started: beside its project's chats on an opened Duo, on top of what is
  /// open on a phone.
  func openStarted(
    _ id: GatewayItemID, in project: GatewayItem<NessaChannel>?, wide: Bool, reduceMotion: Bool
  ) {
    let chat = NessaRoute.chat(id: id, focusComposer: false)
    guard wide else {
      append(chat, in: paths.tab)
      return
    }
    if let project {
      setProjectTab(.threads, for: project.id)
      paths.remember(chat, for: project.id, tab: .threads)
      show([.projectThreads(project), chat], in: .projects, reduceMotion: reduceMotion)
    } else {
      show([chat], in: .today, reduceMotion: reduceMotion)
    }
  }

  func openChat(_ id: GatewayItemID, reduceMotion: Bool) {
    show([.chat(id: id, focusComposer: false)], in: .today, reduceMotion: reduceMotion)
  }

  func openAlerted(_ target: WorkAlertsModel.Target, reduceMotion: Bool) {
    // What was being written there stays as its draft.
    newChat = nil
    switch target {
    case .chat(let id):
      openChat(id, reduceMotion: reduceMotion)
    case .handoff(let id, let gateway):
      show([.place(.handoff(id), on: gateway)], in: .today, reduceMotion: reduceMotion)
    }
  }

  func openSidebar(wide: Bool, sidebarFits: Bool, reduceMotion: Bool) {
    if wide && sidebarFits {
      withAnimation(reduceMotion ? nil : NessaDrawerStyle.motion) { sidebarBeside = true }
      return
    }
    withAnimation(reduceMotion ? nil : NessaDrawerStyle.motion) { sidebarOpen = true }
  }

  func closeSidebar(reduceMotion: Bool) {
    withAnimation(reduceMotion ? nil : NessaDrawerStyle.motion) { sidebarOpen = false }
  }

  func hideSidebarBeside(reduceMotion: Bool) {
    withAnimation(reduceMotion ? nil : NessaDrawerStyle.motion) { sidebarBeside = false }
  }

  func toggleDetailExpanded(reduceMotion: Bool) {
    withAnimation(reduceMotion ? nil : NessaMotion.standard()) {
      detailExpanded.toggle()
    }
  }

  /// Removes `projectTabs` entries for projects no longer present in any tab's stack. One in
  /// `left`, the stack just gone from, keeps its place while its screen slides away.
  func pruneProjectTabs(left: [NessaRoute] = []) {
    let open = Set(
      (paths.all + left).compactMap { route -> GatewayItemID? in
        if case .projectThreads(let item) = route { return item.id }
        return nil
      }
    )
    let kept = projectTabs.filter { open.contains($0.key) }
    if kept != projectTabs { projectTabs = kept }
  }

  func prune(removing gateways: Set<GatewayID>) {
    paths.prune(removing: gateways)
    if let newChat, gateways.contains(newChat.gateway) { self.newChat = nil }
    pruneProjectTabs()
  }
}

/// Resolves any ``NessaRoute`` into its screen and constructs ``WorkContext`` closures without
/// coupling `AppCoordinator` to every feature view's type graph.
struct RouteDestinationView: View {
  let route: NessaRoute
  let tab: NessaHomeTab
  var base: [NessaRoute]? = nil
  var shown: NessaRoute? = nil
  let isWideWorkspace: Bool

  let dependencies: NessaDependencies
  let gateways: GatewaysViewModel
  let linkStore: DesktopLinkViewModel
  let cloudStore: NessaCloudViewModel
  let organizationStore: OrganizationSignInViewModel
  let outgoing: OutgoingMessagesViewModel
  let reviews: ChangeReviews
  let alerts: WorkAlertsModel
  let navigation: AppNavigation
  let canConnect: Bool
  let onEnter: (Bool) -> Void
  let onConnect: () -> Void
  let onConnectMac: (CloudMac) -> Void

  @AppStorage(NessaAppearance.storageKey) private var appearanceRaw = NessaAppearance.system.rawValue

  private var store: MessagesViewModel { gateways.current }

  private var appearanceBinding: Binding<NessaAppearance> {
    Binding(
      get: { NessaAppearance(rawValue: appearanceRaw) ?? .system },
      set: { appearanceRaw = $0.rawValue }
    )
  }

  var body: some View {
    let owner = route.gatewayID.flatMap { gateways.destination(for: $0) }
    screen.leadsToChats(of: owner?.store) { address in
      if let owner { follow(address, at: owner) }
    }
  }

  /// Opens the chat words lead to, over what they stand in, so Back returns there.
  private func follow(_ address: ChatAddress, at owner: GatewaysViewModel.Destination) {
    let chat = GatewayItemID(gateway: owner.gateway, raw: address.chat)
    navigation.sought = address.turn.map { SoughtMessage(chat: chat, turn: $0) }
    work(at: owner).openChat(address.chat)
  }

  @ViewBuilder private var screen: some View {
    switch route {
    case .chat(let id, let focusComposer, let inPlace):
      GatewayRouteContent(destination: gateways.destination(for: id.gateway)) { owner in
        NessaThreadView(
          store: owner.store, outgoing: outgoing, conversationID: id.raw,
          gatewayEntry: owner.entry, dictation: dependencies.makeDictationViewModel(),
          autoFocusComposer: focusComposer, fadesIn: inPlace,
          sought: navigation.sought?.chat == id ? navigation.sought : nil,
          onSought: { if navigation.sought == $0 { navigation.sought = nil } },
          work: work(at: owner)
        )
      }

    case .decisions:
      DecisionsView(
        gateways: gateways,
        onOpen: { id in navigation.append(.chat(id: id, focusComposer: false), in: tab, after: base) },
        onInspect: { id, project in
          navigation.append(.decision(id: id, project: project), in: tab, after: base)
        },
        shown: navigation.asked(in: shown)
      )

    case .decision(let id, let project):
      GatewayRouteContent(destination: gateways.destination(for: id.gateway)) { _ in
        // Opening the chat replaces the pager, so going back returns to the inbox.
        DecisionPager(
          gateways: gateways, startID: id, project: project,
          onShow: { navigation.paged = (id, $0) },
          onDone: { navigation.paths.replaceTop(route, with: nil, in: tab) },
          onFollow: { address, gateway in
            if let owner = gateways.destination(for: gateway) { follow(address, at: owner) }
          }
        ) { opened in
          navigation.paths.removeLast(in: tab)
          navigation.append(.chat(id: opened, focusComposer: false), in: tab, after: base)
        }
      }

    case .agents:
      AgentsView(
        gateways: gateways,
        onOpen: { id in navigation.append(.chat(id: id, focusComposer: false), in: tab, after: base) },
        onRead: { id in navigation.append(.decision(id: id, project: nil), in: tab, after: base) },
        shown: navigation.asked(in: shown) ?? shown?.conversationID
      )

    case .task(let id):
      GatewayRouteContent(destination: gateways.destination(for: id.gateway)) { owner in
        TaskDetailCoordinator(
          tasks: owner.tasks,
          store: owner.store,
          gateway: id.gateway,
          taskID: id.raw,
          computerName: gateways.showsComputerSwitcher ? gateways.label(for: id.gateway) : nil,
          onOpenChat: { work(at: owner).openChat($0) }
        )
      }

    case .place(let place, let gateway):
      GatewayRouteContent(destination: gateways.destination(for: gateway)) { owner in
        ProjectPlaceView(place: place, context: work(at: owner, showing: route))
      }

    case .channel(let item):
      GatewayRouteContent(destination: gateways.destination(for: item.gateway)) { owner in
        let channel = item.value
        ChannelChatsView(
          store: owner.store, channel: channel, gatewayEntry: owner.entry,
          dictation: dependencies.makeDictationViewModel(),
          outgoing: outgoing,
          onOpen: { rawID in
            navigation.append(
              .chat(id: GatewayItemID(gateway: item.gateway, raw: rawID), focusComposer: false),
              in: tab, after: base
            )
          },
          onStart: { first, coordinator in
            outgoing.start(
              first, channel: channel.channelId,
              conversationID: coordinator, agent: channel.agent,
              entry: owner.entry, store: owner.store
            )
          },
          onShowThreads: {
            if isWideWorkspace {
              navigation.openThreads(of: item, in: tab, after: base)
            } else {
              navigation.turn(route, to: .threads, of: item, in: tab)
            }
          },
          onShown: { rawID in
            navigation.paths.note(
              project: item.id, opensAt: GatewayItemID(gateway: item.gateway, raw: rawID)
            )
          },
          work: work(at: owner)
        )
        .modifier(
          PlacesAbove(tabs: isWideWorkspace ? nil : projectTabs(of: item, at: owner)) {
            navigation.turn(route, to: $0, of: item, in: tab)
          })
      }

    case .projectThreads(let item):
      GatewayRouteContent(destination: gateways.destination(for: item.gateway)) { owner in
        let repository = GitHubReads.Project(gateway: item.gateway, id: item.value.channelId)
        Group {
          if isWideWorkspace {
            projectPlace(navigation.activeProjectTab(for: item.id), of: item, at: owner)
          } else {
            let tabs = projectTabs(of: item, at: owner)
            ProjectPages(
              name: item.value.name, tabs: tabs,
              tab: ProjectPageTab.shown(navigation.activeProjectTab(for: item.id), of: tabs),
              onSelect: { navigation.turn(route, to: $0, of: item, in: tab) }
            ) { projectPlace($0, of: item, at: owner) }
          }
        }
        // Whether GitHub is one of the places.
        .task(id: owner.store.connected) {
          let work = dependencies.work(for: owner.store)
          guard owner.store.connected, work.github != nil, let files = work.files else { return }
          _ = try? await GitHubReads.shared.readRepository(of: repository, from: files)
        }
      }

    case .settings:
      SettingsCoordinator(
        gateways: gateways,
        desktop: linkStore,
        organization: organizationStore,
        cloud: cloudStore,
        selected: isWideWorkspace ? SettingsPlace(route: shown) : nil,
        onOpen: { place in
          navigation.append(
            place.route(gateway: gateways.currentGatewayID), in: tab, after: base)
        }
      )

    case .account:
      if cloudStore.account == nil {
        AccountSignInScreen(
          trouble: cloudStore.signInTrouble, signingIn: cloudStore.phase == .signingIn,
          onStaySignedOut: cloudStore.endedElsewhere
            ? { Task { await cloudStore.signOut() } } : nil
        ) { cloudStore.signIn(findingMacs: false) }
      } else {
        AccountView(cloud: cloudStore) { navigation.paths.replaceTop(.account, with: nil, in: tab) }
      }

    case .organization:
      OrganizationDetailView(
        store: store, organization: organizationStore,
        onRouteChanged: { onEnter(false) },
        onSignedOut: { navigation.paths.replaceTop(.organization, with: nil, in: tab) }
      )

    case .devices:
      DevicesView(
        store: store, gateways: gateways, desktop: linkStore, organization: organizationStore,
        cloud: cloudStore,
        onMacDetail: { navigation.append(.macDetail($0), in: tab, after: base) },
        onOrganization: { navigation.append(.organization, in: tab, after: base) },
        onConnect: onConnectMac
      )

    case .macDetail(let id):
      MacDetailView(
        desktopID: id, store: store, gateways: gateways, desktop: linkStore,
        organization: organizationStore,
        onShowChats: { navigation.append(.linkedChats(id), in: tab, after: base) },
        onConnect: onConnect,
        onSwitch: {
          linkStore.select(id)
          onEnter(true)
        },
        canConnect: canConnect,
        onRouteChanged: { onEnter(false) },
        onForgotten: { navigation.paths.replaceTop(.macDetail(id), with: nil, in: tab) }
      )

    case .alerts:
      WorkAlertsView(alerts: alerts)

    case .appearance:
      AppearanceScreen(appearance: appearanceBinding)

    case .about:
      AboutView()

    case .archived(let gateway):
      GatewayRouteContent(destination: gateways.destination(for: gateway)) { owner in
        ArchivedChatsView(store: owner.store) { rawID in
          navigation.append(
            .chat(id: GatewayItemID(gateway: gateway, raw: rawID), focusComposer: false),
            in: tab, after: base
          )
        }
      }

    case .linkedChats(let id):
      LinkedDesktopChatsView(desktopID: id, store: linkStore) {
        navigation.append(.linkedChat(id, $0), in: tab, after: base)
      }

    case .linkedChat(let desktopID, let id):
      LinkedDesktopThreadView(desktopID: desktopID, store: linkStore, conversationID: id)
    }
  }

  private func projectTabs(
    of item: GatewayItem<NessaChannel>, at owner: GatewaysViewModel.Destination
  ) -> [ProjectPageTab] {
    ProjectPageTab.workspaceSideTabs(
      work: dependencies.work(for: owner.store),
      linked: GitHubReads.shared.linked(
        GitHubReads.Project(gateway: item.gateway, id: item.value.channelId)))
  }

  @ViewBuilder
  private func projectPlace(
    _ activePlace: ProjectPageTab, of item: GatewayItem<NessaChannel>,
    at owner: GatewaysViewModel.Destination
  ) -> some View {
    let channel = item.value
    let context = ProjectPageContext(place: work(at: owner), project: channel, active: true)
    switch activePlace {
    case .files: FilesCoordinator(context: context)
    case .github: GitHubCoordinator(context: context)
    case .terminals: TerminalsCoordinator(context: context)
    case .browser: BrowserCoordinator(context: context)
    case .handoffs: HandoffsCoordinator(context: context)
    case .threads: projectChats(of: item)
    }
  }

  private func projectChats(of item: GatewayItem<NessaChannel>) -> some View {
    ProjectCoordinator(
      gateways: gateways,
      project: item,
      selectedChatID: shown?.conversationID,
      coordinatorOpen: { if case .channel = shown { true } else { false } }(),
      onOpenChat: { chatID in
        navigation.append(.chat(id: chatID, focusComposer: false), in: tab, after: base)
      },
      onOpenCoordinator: { proj in
        navigation.append(.channel(proj), in: tab, after: base)
      },
      onNewChat: {
        let id = item.value.channelId
        navigation.newChat = NewChatRequest(
          gateway: item.gateway, project: id == NessaChannel.defaultID ? nil : id)
      }
    )
  }

  private func work(
    at owner: GatewaysViewModel.Destination, showing currentRoute: NessaRoute? = nil
  ) -> WorkContext {
    WorkContext(
      gateway: owner.gateway, store: owner.store, work: dependencies.work(for: owner.store),
      outgoing: outgoing, entry: owner.entry, reviews: reviews,
      makeDictation: dependencies.makeDictationViewModel,
      open: { place in
        if case .newChat(let project, let draft) = place {
          navigation.newChat = NewChatRequest(
            gateway: owner.gateway, project: project, draft: draft)
        } else {
          navigation.append(.place(place, on: owner.gateway), in: tab, after: base)
        }
      },
      replace: { place in
        guard let currentRoute else { return }
        navigation.replace(currentRoute, with: .place(place, on: owner.gateway), in: tab)
      },
      openChat: { id in
        let chat = GatewayItemID(gateway: owner.gateway, raw: id)
        navigation.paths[tab] = NessaRoute.opening(chat: chat, in: base ?? navigation.paths[tab])
      },
      close: {
        if let currentRoute { navigation.close(currentRoute, in: tab) }
      },
      shown: shown?.place,
      opened: base.map { $0.count < navigation.paths[tab].count } ?? false,
      computers: { gateways.computers },
      on: { id in
        gateways.destination(for: id).map {
          work(at: $0, showing: currentRoute)
        }
      }
    )
  }
}

/// The row of a project's places over its coordinator chat, on a phone.
private struct PlacesAbove: ViewModifier {
  let tabs: [ProjectPageTab]?
  let onSelect: (ProjectPageTab?) -> Void

  func body(content: Content) -> some View {
    if let tabs {
      content.messagesBar(edge: .top) {
        ProjectPlacesRow(tabs: tabs, selection: Binding(get: { nil }, set: onSelect))
      }
    } else {
      content
    }
  }
}
