import NessaDesignSystem
import Observation
import SwiftUI

/// Owns all in-memory navigation state across the four top-level tabs, project place tabs,
/// per-place memory, sidebar visibility, and Duo detail expansion.
@MainActor @Observable final class AppNavigation {
  var paths = HomePaths()
  /// The active place tab for each open project page; absent projects default to `.threads`.
  var projectTabs: [GatewayItemID: ProjectPageTab] = [:]
  /// The decision a pager moved on to by itself, and the one it was opened at.
  var paged: (from: GatewayItemID, to: GatewayItemID)?
  /// Whether the slide-over sidebar drawer is uncovered (phone / closed Duo / upright Duo).
  var sidebarOpen = false
  /// Whether the docked sidebar is shown beside the columns on a landscape workspace.
  var sidebarBeside = true
  /// Whether the Duo detail column is expanded to cover sidebar and list.
  var detailExpanded = false

  func activeProjectTab(for projectID: GatewayItemID) -> ProjectPageTab {
    projectTabs[projectID] ?? .threads
  }

  func setProjectTab(_ tab: ProjectPageTab, for projectID: GatewayItemID) {
    guard projectTabs[projectID] != tab else { return }
    projectTabs[projectID] = tab
    // When switching places inside a project on Duo, collapse any pushed detail from the
    // previous place so `WorkspaceColumns` shows the new place's remembered item or empty state.
    let activePath = paths.active
    if let index = activePath.lastIndex(where: {
      if case .projectThreads(let item) = $0 { return item.id == projectID }
      return false
    }), index < activePath.count - 1 {
      paths[paths.tab] = Array(activePath[...index])
    }
  }

  func columns(
    for paths: HomePaths,
    wide: Bool,
    project: (GatewayItemID) -> GatewayItem<NessaChannel>?
  ) -> WorkspaceColumns? {
    guard wide else { return nil }
    return WorkspaceColumns(
      paths.active,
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
      paths.replaceTop(route, with: next, in: tab)
    }
  }

  /// Moves the stack to `routes`, disabling animations only for in-place chat creation.
  func navigate(to routes: [NessaRoute], in tab: NessaHomeTab? = nil) {
    let target = tab ?? paths.tab
    withTransaction(NessaRoute.transaction(from: paths[target], to: routes)) {
      paths[target] = routes
    }
  }

  /// Opens what the sidebar picked in place of whatever was open, as the sidebar closes.
  func show(_ routes: [NessaRoute], reduceMotion: Bool) {
    detailExpanded = false
    navigate(to: routes, in: paths.tab)
    closeSidebar(reduceMotion: reduceMotion)
  }

  func openChannel(_ channel: GatewayItem<NessaChannel>, reduceMotion: Bool) {
    paths.tab = .projects
    show([.channel(channel)], reduceMotion: reduceMotion)
  }

  func openChat(_ id: GatewayItemID, reduceMotion: Bool) {
    paths.tab = .today
    show([.chat(id: id, focusComposer: false)], reduceMotion: reduceMotion)
  }

  func openAlerted(_ target: WorkAlertsModel.Target, reduceMotion: Bool) {
    switch target {
    case .chat(let id):
      openChat(id, reduceMotion: reduceMotion)
    case .handoff(let id, let gateway):
      paths.tab = .today
      show([.place(.handoff(id), on: gateway)], reduceMotion: reduceMotion)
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

  /// Removes `projectTabs` entries for projects no longer present in any tab's stack.
  func pruneProjectTabs() {
    let open = Set(
      paths.all.compactMap { route -> GatewayItemID? in
        if case .projectThreads(let item) = route { return item.id }
        return nil
      }
    )
    let kept = projectTabs.filter { open.contains($0.key) }
    if kept != projectTabs { projectTabs = kept }
  }

  func prune(removing gateways: Set<GatewayID>) {
    paths.prune(removing: gateways)
    pruneProjectTabs()
  }
}

/// Resolves any ``NessaRoute`` into its v2 feature coordinator (or legacy fallback for secondary
/// sub-views) and constructs ``WorkContext`` closures without coupling `AppCoordinator` to every
/// feature view's type graph.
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
    switch route {
    case .chat(let id, _, _):
      GatewayRouteContent(destination: gateways.destination(for: id.gateway)) { owner in
        ChatCoordinator(
          store: owner.store,
          outgoing: outgoing,
          conversationID: id.raw,
          gatewayEntry: owner.entry,
          dictation: dependencies.makeDictationViewModel(),
          work: work(at: owner),
          onOpenChanges: {
            navigation.append(.place(.changes(chat: id.raw), on: id.gateway), in: tab, after: base)
          },
          onOpenQuestion: { _ in
            navigation.append(.decision(id: id, project: nil), in: tab, after: base)
          },
          onOpenArtifact: { artifactID in
            navigation.append(
              .place(.artifact(artifactID, chat: id.raw), on: id.gateway), in: tab, after: base
            )
          }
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
          onDone: { navigation.paths.replaceTop(route, with: nil, in: tab) }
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

    case .tasks(let project):
      if let project {
        GatewayRouteContent(destination: gateways.destination(for: project.gateway)) { _ in
          TasksView(
            gateways: gateways, project: project, shown: shown?.taskID,
            onOpen: { navigation.append(.task($0), in: tab, after: base) }
          )
        }
      } else {
        TasksCoordinator(
          gateways: gateways,
          selectedTaskID: shown?.taskID,
          onOpenTask: { navigation.append(.task($0), in: tab, after: base) }
        )
      }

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
        placeDestination(place, at: owner, gateway: gateway)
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
          onShowThreads: { navigation.append(.projectThreads(item), in: tab, after: base) },
          onShown: { rawID in
            navigation.paths.note(
              project: item.id, opensAt: GatewayItemID(gateway: item.gateway, raw: rawID)
            )
          },
          work: work(at: owner)
        )
      }

    case .projectThreads(let item):
      GatewayRouteContent(destination: gateways.destination(for: item.gateway)) { owner in
        projectDestination(for: item, at: owner)
      }

    case .settings:
      SettingsCoordinator(
        gateways: gateways,
        desktop: linkStore,
        organization: organizationStore,
        cloud: cloudStore,
        alerts: alerts,
        isSplitLayout: isWideWorkspace,
        onOpenSection: isWideWorkspace
          ? nil
          : { section in
            switch section {
            case .account: navigation.append(.account, in: tab, after: base)
            case .devices: navigation.append(.devices, in: tab, after: base)
            case .alerts: navigation.append(.alerts, in: tab, after: base)
            case .appearance: navigation.append(.appearance, in: tab, after: base)
            case .archivedChats:
              navigation.append(.archived(gateways.currentGatewayID), in: tab, after: base)
            case .about: navigation.append(.about, in: tab, after: base)
            }
          },
        onMacDetail: { navigation.append(.macDetail($0), in: tab, after: base) },
        onOrganization: { navigation.append(.organization, in: tab, after: base) },
        onConnectMac: onConnectMac,
        onOpenArchivedChat: { rawID in
          navigation.append(
            .chat(id: GatewayItemID(gateway: gateways.currentGatewayID, raw: rawID), focusComposer: false),
            in: tab, after: base
          )
        }
      )

    case .account:
      AccountView(cloud: cloudStore) { navigation.paths.replaceTop(.account, with: nil, in: tab) }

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

  @ViewBuilder
  private func projectDestination(
    for item: GatewayItem<NessaChannel>,
    at owner: GatewaysViewModel.Destination
  ) -> some View {
    let channel = item.value
    let projectWork = dependencies.work(for: owner.store)
    let activePlace = navigation.activeProjectTab(for: item.id)
    let repoKey = GitHubReads.Project(gateway: item.gateway, id: channel.channelId)

    switch activePlace {
    case .files:
      if let filesGateway = projectWork.files {
        FilesCoordinator(
          gateway: filesGateway,
          projectID: channel.channelId,
          selectedPath: {
            if case .place(.file(_, let path, _), _) = shown { return path }
            return nil
          }(),
          onOpenFile: { path in
            navigation.append(
              .place(.file(project: channel.channelId, path: path), on: item.gateway),
              in: tab, after: base
            )
          }
        )
      } else {
        legacyProjectThreads(for: item, at: owner)
      }

    case .github:
      if let githubGateway = projectWork.github,
        let repo = GitHubReads.shared.repositories[repoKey] ?? nil
      {
        GitHubCoordinator(
          gateway: githubGateway,
          repository: repo,
          selectedItem: {
            switch shown {
            case .place(.pull(let pr, _), _): return pr
            case .place(.issue(let issue, _), _): return issue
            default: return nil
            }
          }(),
          onOpenPull: { pr in
            navigation.append(
              .place(.pull(pr, project: channel.channelId), on: item.gateway),
              in: tab, after: base
            )
          },
          onOpenIssue: { issue in
            navigation.append(
              .place(.issue(issue, project: channel.channelId), on: item.gateway),
              in: tab, after: base
            )
          }
        )
      } else {
        legacyProjectThreads(for: item, at: owner)
      }

    case .terminals:
      TerminalsCoordinator(
        context: ProjectPageContext(place: work(at: owner), project: channel, active: true)
      )

    case .browser:
      BrowserCoordinator(
        context: ProjectPageContext(place: work(at: owner), project: channel, active: true)
      )

    case .handoffs:
      if let handoffsGateway = projectWork.handoffs {
        HandoffsCoordinator(
          gateway: handoffsGateway,
          isChatInProject: { chatID in
            owner.store.conversations.first(where: { $0.id == chatID })?.channelId
              == channel.channelId
          },
          selectedHandoffID: {
            if case .place(.handoff(let id, _), _) = shown { return id }
            return nil
          }(),
          onOpenHandoff: { handoff in
            navigation.append(
              .place(.handoff(handoff.id, project: channel.channelId), on: item.gateway),
              in: tab, after: base
            )
          }
        )
      } else {
        legacyProjectThreads(for: item, at: owner)
      }

    case .threads:
      ProjectCoordinator(
        gateways: gateways,
        project: item,
        hasRepository: GitHubReads.shared.linked(repoKey),
        selectedChatID: shown?.conversationID,
        onOpenChat: { chatID in
          navigation.append(.chat(id: chatID, focusComposer: false), in: tab, after: base)
        },
        onOpenCoordinator: { proj in
          navigation.append(.channel(proj), in: tab, after: base)
        },
        onOpenDetails: {},
        onToggleExpand: { navigation.toggleDetailExpanded(reduceMotion: false) }
      )

    case .tasks, .artifacts:
      legacyProjectThreads(for: item, at: owner)
    }
  }

  private func legacyProjectThreads(
    for item: GatewayItem<NessaChannel>,
    at owner: GatewaysViewModel.Destination
  ) -> some View {
    let channel = item.value
    return ProjectThreadsView(
      store: owner.store, channel: channel, gatewayEntry: owner.entry,
      dictation: dependencies.makeDictationViewModel(),
      outgoing: outgoing,
      onOpen: { rawID in
        navigation.append(
          .chat(id: GatewayItemID(gateway: item.gateway, raw: rawID), focusComposer: false),
          in: tab, after: base
        )
      },
      onStart: { first in
        start(first, channel: channel.channelId, at: owner)
      },
      work: work(at: owner),
      tasks: owner.tasks.available
        ? ProjectThreadsView.TasksTab(
          gateways: gateways,
          project: GatewayItemID(gateway: item.gateway, raw: channel.channelId),
          onOpen: { navigation.append(.task($0), in: tab, after: base) }
        )
        : nil,
      tab: Binding(
        get: { navigation.activeProjectTab(for: item.id) },
        set: { navigation.setProjectTab($0, for: item.id) }
      ),
      shownChat: shown?.conversationID?.raw,
      shownTask: shown?.taskID
    )
  }

  @ViewBuilder
  private func placeDestination(
    _ place: ProjectPlace,
    at owner: GatewaysViewModel.Destination,
    gateway: GatewayID
  ) -> some View {
    let projectWork = dependencies.work(for: owner.store)
    switch place {
    case .changes(let chat):
      ChangesCoordinator(context: work(at: owner, showing: route), chat: chat)

    case .file(let project, let path, _):
      if let filesGateway = projectWork.files {
        FileViewerCoordinator(
          gateway: filesGateway,
          projectID: project,
          filePath: path
        )
      } else {
        ProjectPlaceView(place: place, context: work(at: owner, showing: route))
      }

    case .pull(let item, _):
      if let githubGateway = projectWork.github {
        PullDetailCoordinator(
          gateway: githubGateway,
          item: item,
          onOpenFile: { path in
            navigation.append(.place(.pullFile(item, path: path), on: gateway), in: tab, after: base)
          }
        )
      } else {
        ProjectPlaceView(place: place, context: work(at: owner, showing: route))
      }

    case .newChat(let project, let draft):
      NewChatCoordinator(
        context: work(at: owner, showing: route),
        project: project,
        initialDraft: draft ?? ""
      ) { _, _, _ in
        navigation.paths.replaceTop(route, with: nil, in: tab)
      }

    default:
      ProjectPlaceView(place: place, context: work(at: owner, showing: route))
    }
  }

  private func work(
    at owner: GatewaysViewModel.Destination, showing currentRoute: NessaRoute? = nil
  ) -> WorkContext {
    WorkContext(
      gateway: owner.gateway, store: owner.store, work: dependencies.work(for: owner.store),
      outgoing: outgoing, entry: owner.entry, reviews: reviews,
      makeDictation: dependencies.makeDictationViewModel,
      open: { navigation.append(.place($0, on: owner.gateway), in: tab, after: base) },
      replace: { place in
        guard let currentRoute else { return }
        navigation.replace(currentRoute, with: .place(place, on: owner.gateway), in: tab)
      },
      openChat: { id in
        let chat = GatewayItemID(gateway: owner.gateway, raw: id)
        navigation.paths[tab] = NessaRoute.opening(chat: chat, in: base ?? navigation.paths[tab])
      },
      close: {
        if let currentRoute { navigation.paths.replaceTop(currentRoute, with: nil, in: tab) }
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

  private func start(
    _ first: HomeFirstMessage, channel: String?, at owner: GatewaysViewModel.Destination
  ) {
    let id = outgoing.start(first, channel: channel, entry: owner.entry, store: owner.store)
    navigation.append(
      .chat(id: GatewayItemID(gateway: owner.gateway, raw: id), focusComposer: false),
      in: tab, after: base
    )
  }
}
