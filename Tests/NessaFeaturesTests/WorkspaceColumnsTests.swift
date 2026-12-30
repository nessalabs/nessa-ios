import NessaDesignSystem
import Testing

@testable import NessaFeatures

private let mac = GatewayID(rawValue: "gw-1")!
private let project = GatewayItem(
  gateway: mac, value: NessaChannel(channelId: "p", name: "API", folder: "/api"))
private let threads = NessaRoute.projectThreads(project)
private let chat = NessaRoute.chat(id: GatewayItemID(gateway: mac, raw: "c"), focusComposer: false)
private let loose = NessaRoute.chat(id: GatewayItemID(gateway: mac, raw: "x"), focusComposer: false)
private let changes = NessaRoute.place(.changes(chat: "c"), on: mac)
private let guide = NessaRoute.place(.changeGuide(chat: "c"), on: mac)
private let file = NessaRoute.place(.changedFile(chat: "c", path: "a.swift"), on: mac)
private let projectFile = NessaRoute.place(.file(project: "p", path: "Sources/App.swift"), on: mac)
private let terminal = NessaRoute.place(.terminal("term-1"), on: mac)

private func columns(
  _ path: [NessaRoute],
  projectTab: (GatewayItemID) -> ProjectPageTab = { _ in .threads },
  remembered: (GatewayItemID, ProjectPageTab) -> NessaRoute? = { _, _ in nil }
) -> WorkspaceColumns {
  WorkspaceColumns(path, projectTab: projectTab, remembered: remembered) {
    $0.raw == "c" ? project : nil
  }
}

@Test func aChatStandsBesideItsProject() {
  let shown = columns([chat])
  #expect(shown.list == [threads])
  #expect(shown.detail == chat)
  #expect(shown.detailBack == nil)
  #expect(columns([threads, chat]).list == [threads])
}

@Test func aProjectOpensOnItsOwnChat() {
  for path in [[threads], [.channel(project)], [.channel(project), threads]] {
    let shown = columns(path)
    #expect(shown.list.last == threads)
    #expect(shown.detail == .channel(project))
    #expect(shown.listBack == nil)
  }
}

@Test func changesOpenBesideTheChatAndThenBesideAFile() {
  let beside = columns([threads, chat, changes])
  #expect(beside.list == [threads, chat, changes])
  #expect(beside.detail == chat)
  #expect(beside.listBack == [threads, chat])
  let read = columns([threads, chat, changes, file])
  #expect(read.list == [threads, chat, changes])
  #expect(read.detail == file)
  #expect(read.detailBack == nil)
  #expect(read.listBack == [threads, chat])
}

@Test func aThingOpenedFromAThingGoesBackToIt() {
  #expect(columns([threads, chat, file]).detailBack == [threads, chat])
}

@Test func aListAloneTakesTheWidthUntilARowIsChosen() {
  #expect(columns([.agents]).list == [])
  #expect(columns([.agents]).detail == .agents)
  #expect(columns([.agents, loose]).list == [.agents])
  #expect(columns([.agents, loose]).detail == loose)
}

@Test func aChatInNoProjectAndHomeStandAlone() {
  #expect(columns([loose]).list == [])
  #expect(columns([loose]).detail == loose)
  #expect(columns([]).detail == nil)
}

@Test func nonChatProjectPlacesStartEmptyInsteadOfShowingCoordinator() {
  for place: ProjectPageTab in [.files, .github, .terminals, .browser, .handoffs] {
    let shown = columns([threads], projectTab: { _ in place })
    #expect(shown.list == [threads])
    #expect(shown.detail == nil)
    #expect(shown.listBack == nil)
    #expect(shown.detailBack == nil)
  }
}

@Test func nonChatProjectPlaceRestoresRememberedDetail() {
  let shown = columns(
    [threads],
    projectTab: { _ in .files },
    remembered: { id, tab in
      id == project.id && tab == .files ? projectFile : nil
    }
  )
  #expect(shown.list == [threads])
  #expect(shown.detail == projectFile)
  #expect(shown.listBack == nil)
}

@Test func switchingProjectPlacesRestoresEachPlacesOwnDetail() {
  var paths = HomePaths()
  paths.remember(projectFile, for: project.id, tab: .files)
  paths.remember(terminal, for: project.id, tab: .terminals)

  let inFiles = columns(
    [threads],
    projectTab: { _ in .files },
    remembered: { paths.remembered(for: $0, tab: $1) }
  )
  #expect(inFiles.detail == projectFile)

  let inGitHub = columns(
    [threads],
    projectTab: { _ in .github },
    remembered: { paths.remembered(for: $0, tab: $1) }
  )
  #expect(inGitHub.detail == nil)

  let inTerminals = columns(
    [threads],
    projectTab: { _ in .terminals },
    remembered: { paths.remembered(for: $0, tab: $1) }
  )
  #expect(inTerminals.detail == terminal)
}

@Test func projectChatsTabRestoresRememberedChatOrDefaultsToCoordinator() {
  let defaultShown = columns([threads], projectTab: { _ in .threads })
  #expect(defaultShown.detail == .channel(project))

  let rememberedShown = columns(
    [threads],
    projectTab: { _ in .threads },
    remembered: { _, tab in tab == .threads ? chat : nil }
  )
  #expect(rememberedShown.detail == chat)
}

@Test func theGuidesWordsStayOnTheLeftOfItsCode() {
  let code = columns([chat, changes, guide])
  #expect(code.list.last == changes && code.detail == guide)
  #expect(code.listRoom == .shared)
  // A whole file opened from the code leads back to it.
  let whole = columns([chat, changes, guide, file])
  #expect(whole.list.last == changes && whole.detail == file)
  #expect(whole.detailBack == [chat, changes, guide])
  #expect(whole.listRoom == .shared)
  #expect(columns([chat, changes, file]).listRoom == .narrow)
  #expect(rooted([]).listRoom == .window)
}

private func rooted(_ path: [NessaRoute]) -> WorkspaceColumns {
  WorkspaceColumns(path, rooted: true) { $0.raw == "c" ? project : nil }
}

@Test func whatOpensFromATabStandsBesideThatTab() {
  #expect(rooted([]).showsRoot)
  #expect(rooted([]).detail == nil)
  for thing in [chat, loose] {
    let shown = rooted([thing])
    #expect(shown.showsRoot)
    #expect(shown.list == [])
    #expect(shown.detail == thing)
    #expect(shown.detailBack == nil)
  }
  #expect(rooted([chat, file]).detailBack == [chat])
}

@Test func changesOpenedFromATabLeadBackToIt() {
  let shown = rooted([chat, changes])
  #expect(!shown.showsRoot)
  #expect(shown.list == [chat, changes])
  #expect(shown.detail == chat)
  #expect(shown.listBack == [chat])
}

@Test func settingsTakeTheWholeWindowAndOpenOnAppearance() {
  let shown = rooted([.settings])
  #expect(shown.fillsWindow)
  #expect(shown.list == [.settings])
  #expect(shown.detail == .appearance)
  #expect(shown.listBack == [])
  #expect(rooted([.settings, .about]).detail == .about)
  #expect(!rooted([chat]).fillsWindow)
}

@Test func settingsLeadBackFromEveryTab() {
  // Opened over a project, whose list has no way back of its own.
  #expect(columns([.settings]).listBack == [])
  let shown = columns([threads, .settings])
  #expect(shown.listBack == [threads])
  #expect(shown.fillsWindow)
  #expect(shown.detail == .appearance)
}

@Test func aListOpenedUnderSettingsStandsBesideThem() {
  let shown = columns([threads, chat, .settings, .archived(mac)])
  #expect(shown.list.last == .settings)
  #expect(shown.fillsWindow)
  #expect(shown.detail == .archived(mac))
  #expect(shown.listBack == [threads, chat])
}

@Test func aChatsChangesAreStillInItsProject() {
  let shown = columns([threads, chat, changes])
  #expect(shown.list.last == changes)
  #expect(shown.project == project)
  #expect(shown.detail == chat)
}

@MainActor @Test func settingsOpenOverWhatIsOpenAndOnlyOnce() {
  let navigation = AppNavigation()
  navigation.paths[.today] = [chat]
  navigation.openSettings(reduceMotion: true)
  #expect(navigation.paths[.today] == [chat, .settings])
  navigation.paths[.today].append(.about)
  navigation.openSettings(reduceMotion: true)
  #expect(navigation.paths[.today] == [chat, .settings])
}

@Test func whatIsShownWithoutBeingInThePathIsWhereItsScreensOpenFrom() {
  #expect(columns([threads]).detailBase == [threads, .channel(project)])
  #expect(
    columns([threads], projectTab: { _ in .files }, remembered: { _, _ in projectFile }).detailBase
      == [threads, projectFile])
  #expect(rooted([.settings]).detailBase == [.settings, .appearance])
  #expect(columns([threads, chat]).detailBase == nil)
}

@MainActor @Test func aProjectsChatsAreGoneBackToWhereTheyAreAlreadyOpen() {
  let navigation = AppNavigation()
  navigation.paths[.projects] = [threads, chat]
  navigation.openThreads(of: project, in: .projects)
  #expect(navigation.paths[.projects] == [threads])
  navigation.paths[.today] = [chat]
  navigation.openThreads(of: project, in: .today)
  #expect(navigation.paths[.today] == [chat, threads])
}

@MainActor @Test func aRemovedChatIsLeftInEveryTabAndNotOpenedAtAgain() {
  let id = GatewayItemID(gateway: mac, raw: "c")
  let navigation = AppNavigation()
  navigation.paths[.today] = [chat]
  navigation.paths[.tasks] = [loose]
  navigation.paths[.projects] = [threads]
  navigation.paths.remember(chat, for: project.id, tab: .threads)
  navigation.leave(chat: id)
  #expect(navigation.paths[.today] == [])
  #expect(navigation.paths[.tasks] == [loose])
  #expect(navigation.paths[.projects] == [threads])
  #expect(navigation.paths.remembered(for: project.id, tab: .threads) == nil)
}

@MainActor @Test func aRemovedChatIsLeftUnderOtherScreensAndInPlacesNotShown() {
  let id = GatewayItemID(gateway: mac, raw: "c")
  let navigation = AppNavigation()
  // Something was opened from it, which goes with it.
  navigation.paths[.today] = [.agents, chat, changes, terminal]
  navigation.paths[.projects] = [threads, projectFile]
  // Chats is not the place in view, and would open at the chat once it is.
  navigation.openPlace(.files, of: project, reduceMotion: true)
  navigation.paths.remember(chat, for: project.id, tab: .threads)
  navigation.paths.remember(projectFile, for: project.id, tab: .files)
  navigation.leave(chat: id)
  #expect(navigation.paths[.today] == [.agents])
  #expect(navigation.paths.remembered(for: project.id, tab: .threads) == nil)
  #expect(navigation.paths.remembered(for: project.id, tab: .files) == projectFile)
}

@MainActor @Test func theNewChatSheetGoesWithTheComputerChosenInIt() {
  let other = GatewayID(rawValue: "gw-2")!
  let navigation = AppNavigation()
  navigation.newChat = NewChatRequest(gateway: mac, project: "p")
  let sheet = navigation.newChat?.id
  navigation.newChat?.gateway = other
  navigation.prune(removing: [mac])
  #expect(navigation.newChat?.id == sheet)
  navigation.prune(removing: [other])
  #expect(navigation.newChat == nil)
}

@MainActor @Test func tasksAreFollowedWhileTheyShow() {
  let navigation = AppNavigation()
  let task = NessaRoute.task(GatewayItemID(gateway: mac, raw: "t"))
  func shows(wide: Bool) -> Bool {
    navigation.showsTasks(
      beside: navigation.columns(for: navigation.paths, wide: wide) { _ in nil })
  }
  #expect(!shows(wide: false))
  navigation.paths.tab = .tasks
  #expect(shows(wide: false))
  navigation.paths[.tasks] = [loose]
  #expect(!shows(wide: false))
  // The list still stands beside the chat on an opened Duo.
  #expect(shows(wide: true))
  navigation.paths.tab = .today
  navigation.paths[.today] = [task]
  #expect(shows(wide: false))
}

@Test func chatsInNoProjectHaveNoCoordinatorToOpenAt() {
  let loose = GatewayItem(gateway: mac, value: NessaChannel.noProject)
  let shown = columns([.projectThreads(loose)])
  #expect(shown.list == [.projectThreads(loose)])
  #expect(shown.detail == nil)
  #expect(WorkspaceSidebarValues.place(tab: .projects, project: shown.project) == .loose(mac))
}

@Test func theSidebarLightsTheOpenProjectOrTheTab() {
  #expect(WorkspaceSidebarValues.place(tab: .projects, project: project) == .project(project.id))
  #expect(WorkspaceSidebarValues.place(tab: .tasks, project: nil) == .tab(.tasks))
  #expect(WorkspaceSidebarValues.place(tab: .projects, project: nil) == nil)
}

@MainActor @Test func aProjectsPlaceOpensAsItWasLeftAndAProjectAtItsCoordinator() {
  let navigation = AppNavigation()
  func detail() -> NessaRoute? {
    navigation.columns(for: navigation.paths, wide: true) { _ in project }?.detail
  }
  navigation.openPlace(.files, of: project, reduceMotion: true)
  #expect(navigation.paths.tab == .projects)
  #expect(detail() == nil)
  navigation.append(projectFile, in: .projects, after: [threads])
  navigation.openPlace(.terminals, of: project, reduceMotion: true)
  #expect(detail() == nil)
  navigation.openPlace(.files, of: project, reduceMotion: true)
  #expect(detail() == projectFile)
  navigation.append(chat, in: .projects, after: [threads])
  navigation.openProject(project, reduceMotion: true)
  #expect(detail() == .channel(project))
}

@MainActor @Test func aStartedChatOpensBesideItsProjectsChats() {
  let started = GatewayItemID(gateway: mac, raw: "new")
  let route = NessaRoute.chat(id: started, focusComposer: false)
  let navigation = AppNavigation()
  navigation.openStarted(started, in: project, wide: true, reduceMotion: true)
  #expect(navigation.paths[.projects] == [threads, route])
  navigation.openStarted(started, in: nil, wide: true, reduceMotion: true)
  #expect(navigation.paths.tab == .today)
  #expect(navigation.paths[.today] == [route])
  let phone = AppNavigation()
  phone.paths.tab = .tasks
  phone.openStarted(started, in: project, wide: false, reduceMotion: true)
  #expect(phone.paths[.tasks] == [route])
}

@MainActor @Test func aPlaceReopensAtWhatWasShownLastAndForgetsWhatWasClosed() {
  let navigation = AppNavigation()
  let page = NessaRoute.place(.page(project: "p", address: "a"), on: mac)
  let next = NessaRoute.place(.page(project: "p", address: "b"), on: mac)
  func detail() -> NessaRoute? {
    navigation.columns(for: navigation.paths, wide: true) { _ in project }?.detail
  }
  navigation.openPlace(.browser, of: project, reduceMotion: true)
  navigation.append(page, in: .projects, after: [threads])
  navigation.replace(page, with: next, in: .projects)
  navigation.openPlace(.files, of: project, reduceMotion: true)
  navigation.openPlace(.browser, of: project, reduceMotion: true)
  #expect(detail() == next)
  // Shown from memory alone, it can be replaced and closed all the same.
  navigation.replace(next, with: page, in: .projects)
  #expect(detail() == page)
  navigation.detailExpanded = true
  navigation.close(page, in: .projects)
  #expect(detail() == nil)
  #expect(!navigation.detailExpanded)
}

@MainActor @Test func aPhoneTurnsAProjectsPageInPlace() {
  let navigation = AppNavigation()
  navigation.append(.channel(project), in: .projects)
  navigation.turn(.channel(project), to: .files, of: project, in: .projects)
  #expect(navigation.paths[.projects] == [threads])
  #expect(navigation.activeProjectTab(for: project.id) == .files)
  navigation.turn(threads, to: .browser, of: project, in: .projects)
  #expect(navigation.paths[.projects] == [threads])
  navigation.turn(threads, to: nil, of: project, in: .projects)
  #expect(navigation.paths[.projects] == [.channel(project)])
}

@MainActor @Test func aProjectGoneFromKeepsItsPlaceWhileItSlidesAway() {
  let navigation = AppNavigation()
  navigation.openThreads(of: project, in: .projects)
  #expect(navigation.activeProjectTab(for: project.id) == .threads)
  navigation.setProjectTab(.handoffs, for: project.id)
  navigation.paths[.projects] = []
  navigation.pruneProjectTabs(left: [threads])
  #expect(navigation.activeProjectTab(for: project.id) == .handoffs)
  // Opened again it starts at its chats, and the next step elsewhere forgets it.
  navigation.openThreads(of: project, in: .projects)
  #expect(navigation.activeProjectTab(for: project.id) == .threads)
  navigation.paths[.projects] = []
  navigation.pruneProjectTabs()
  #expect(navigation.projectTabs.isEmpty)
}

@Test func aListTakesTheRoomItsColumnsAreReadIn() {
  func width(sidebar: Bool, _ room: NessaWorkspaceLayout.ListRoom) -> Double {
    Double(
      NessaWorkspaceLayout.resolvedListWidth(
        window: 951, upright: false, sidebarShown: sidebar, room: room))
  }
  #expect(width(sidebar: false, .window) == 476)
  // Beside the sidebar the two share one half, whatever is open on the other.
  #expect(width(sidebar: true, .window) == 267)
  #expect(width(sidebar: false, .narrow) == 340)
  #expect(width(sidebar: true, .narrow) == 267)
  // The guide's words and its code, half and half of what the sidebar leaves.
  #expect(width(sidebar: false, .shared) == 476)
  #expect(width(sidebar: true, .shared) == 372)
}

@MainActor @Test func anOpenedDuoShowsAWaitingQuestionBesideToday() {
  let navigation = AppNavigation()
  navigation.paths.tab = .today
  let ids = ["a", "b", "c", "new"].map { GatewayItemID(gateway: project.id.gateway, raw: $0) }
  func columns(wide: Bool = true) -> WorkspaceColumns? {
    navigation.columns(for: navigation.paths, wide: wide) { _ in nil }
  }
  func settle(_ old: [GatewayItemID], _ new: [GatewayItemID]) {
    navigation.settleTodayQuestion(
      from: .init(listed: old, waiting: old, complete: true, beside: true),
      to: .init(listed: new, waiting: new, complete: true, beside: true))
  }
  #expect(columns()?.detail == nil)
  settle([], Array(ids[0..<3]))
  #expect(columns()?.detail == .decision(id: ids[0], project: nil))
  #expect(columns()?.showsRoot == true)
  #expect(columns(wide: false) == nil)

  // One that arrives before it leaves it open; once it is gone the next one is.
  settle(Array(ids[0..<3]), [ids[3], ids[0], ids[1], ids[2]])
  #expect(navigation.todayQuestion == ids[0])
  settle([ids[3], ids[0], ids[1], ids[2]], [ids[3], ids[1], ids[2]])
  #expect(navigation.todayQuestion == ids[1])

  // Its page moved on by itself: that page stays, and is followed once it closes.
  navigation.paged = (from: ids[1], to: ids[2])
  settle([ids[3], ids[1], ids[2]], [ids[3], ids[2]])
  #expect(navigation.todayQuestion == ids[1])
  #expect(navigation.asked(in: columns()?.detail) == ids[2])
  settle([ids[3], ids[2]], [ids[3]])
  #expect(navigation.todayQuestion == ids[3])
  settle([ids[3]], [])
  #expect(columns()?.detail == nil)

  // What is opened from Today takes its place.
  settle([], [ids[0]])
  let chat = NessaRoute.chat(id: ids[1], focusComposer: false)
  navigation.append(chat, in: .today)
  #expect(columns()?.detail == chat)
}

@MainActor @Test func todayOpensOnItsFirstQuestionHoweverLateItIsRead() {
  let navigation = AppNavigation()
  let ids = ["a", "b", "c", "new"].map { GatewayItemID(gateway: project.id.gateway, raw: $0) }
  var last = AppNavigation.TodayQuestions(
    listed: [], waiting: [], complete: true, beside: true)
  func settle(listed: [GatewayItemID], waiting: [GatewayItemID]) {
    let next = AppNavigation.TodayQuestions(
      listed: listed, waiting: waiting, complete: true, beside: true)
    navigation.settleTodayQuestion(from: last, to: next)
    last = next
  }
  let listed = Array(ids[0..<3])
  settle(listed: listed, waiting: [])
  #expect(navigation.todayQuestion == nil)
  settle(listed: listed, waiting: [ids[2]])
  #expect(navigation.todayQuestion == ids[2])
  settle(listed: listed, waiting: [ids[1], ids[2]])
  #expect(navigation.todayQuestion == ids[1])
  settle(listed: listed, waiting: listed)
  #expect(navigation.todayQuestion == ids[0])
  // One that starts to wait later takes nothing over.
  settle(listed: [ids[3]] + listed, waiting: listed)
  settle(listed: [ids[3]] + listed, waiting: [ids[3]] + listed)
  #expect(navigation.todayQuestion == ids[0])
}

@MainActor @Test func todayOpensOnItsFirstQuestionThoughTheRestIsListedLater() {
  let navigation = AppNavigation()
  let ids = ["a", "b", "c", "new"].map { GatewayItemID(gateway: project.id.gateway, raw: $0) }
  var last = AppNavigation.TodayQuestions(
    listed: [], waiting: [], complete: true, beside: true)
  func settle(_ listed: [GatewayItemID], waiting: [GatewayItemID], complete: Bool) {
    let next = AppNavigation.TodayQuestions(
      listed: listed, waiting: waiting, complete: complete, beside: true)
    navigation.settleTodayQuestion(from: last, to: next)
    last = next
  }
  let listed = Array(ids[0..<3])
  settle([ids[2]], waiting: [ids[2]], complete: false)
  #expect(navigation.todayQuestion == ids[2])
  settle(listed, waiting: [ids[2]], complete: true)
  #expect(navigation.todayQuestion == ids[2])
  settle(listed, waiting: listed, complete: true)
  #expect(navigation.todayQuestion == ids[0])

  // The computer went away and came back with one that is really new.
  settle(listed, waiting: listed, complete: false)
  settle([ids[3]] + listed, waiting: [ids[3]] + listed, complete: true)
  #expect(navigation.todayQuestion == ids[0])
}
