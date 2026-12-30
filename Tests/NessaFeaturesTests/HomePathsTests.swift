import Testing

@testable import NessaFeatures

struct HomePathsTests {
  @Test func eachTabKeepsItsOwnPath() {
    var paths = HomePaths()
    paths[.today] = [.alerts]
    paths[.projects] = [.appearance, .settings]
    #expect(paths.active == [.alerts])
    paths.tab = .projects
    #expect(paths.active == [.appearance, .settings])
    #expect(paths.all == [.alerts, .appearance, .settings])
  }

  @Test func allFourTabsKeepIndependentPaths() throws {
    let mac = try #require(GatewayID(rawValue: "mac"))
    let taskID = GatewayItemID(gateway: mac, raw: "t-1")
    let artifactRoute = NessaRoute.place(.artifact("a-1"), on: mac)

    var paths = HomePaths()
    #expect(paths.tab == .today)
    paths[.today] = [.appearance]
    paths[.projects] = [.settings]
    paths[.tasks] = [.task(taskID)]
    paths[.artifacts] = [artifactRoute]

    #expect(paths.active == [.appearance])
    paths.tab = .projects
    #expect(paths.active == [.settings])
    paths.tab = .tasks
    #expect(paths.active == [.task(taskID)])
    paths.tab = .artifacts
    #expect(paths.active == [artifactRoute])
    #expect(paths.all == [.appearance, .settings, .task(taskID), artifactRoute])
  }

  @Test func selectTabPopsToRootOnReselectAndPreservesStackOnSwitch() {
    var paths = HomePaths()
    paths[.today] = [.alerts, .settings]
    paths[.projects] = [.appearance]

    paths.select(tab: .projects)
    #expect(paths.tab == .projects)
    #expect(paths[.today] == [.alerts, .settings])
    #expect(paths[.projects] == [.appearance])

    paths.select(tab: .projects)
    #expect(paths.tab == .projects)
    #expect(paths[.projects].isEmpty)

    paths.select(tab: .today)
    #expect(paths.active == [.alerts, .settings])
  }

  @Test func onlyTheScreenOnTopIsReplacedOrTakenAway() {
    var paths = HomePaths()
    paths[.today] = [.settings, .account]
    paths.replaceTop(.settings, with: .about, in: .today)
    #expect(paths[.today] == [.settings, .account])
    paths.replaceTop(.account, with: .about, in: .today)
    #expect(paths[.today] == [.settings, .about])
    paths.replaceTop(.about, with: nil, in: .today)
    #expect(paths[.today] == [.settings])
    paths.removeLast(in: .today)
    paths.removeLast(in: .today)
    #expect(paths[.today].isEmpty)
  }

  @Test func aChatIsHeldWhileAnyTabHasIt() throws {
    let chat = GatewayItemID(gateway: try #require(GatewayID(rawValue: "mac")), raw: "a")
    var paths = HomePaths()
    #expect(!paths.holds(chat: chat))
    paths[.today] = [.chat(id: chat, focusComposer: false), .settings]
    paths.tab = .projects
    #expect(paths.holds(chat: chat))
    paths[.today] = []
    paths[.tasks] = [.chat(id: chat, focusComposer: false)]
    #expect(paths.holds(chat: chat))
    paths[.tasks] = []
    #expect(!paths.holds(chat: chat))
  }

  @Test func aProjectHoldsTheChatItOpensAt() throws {
    let mac = try #require(GatewayID(rawValue: "mac"))
    let chat = GatewayItemID(gateway: mac, raw: "lead")
    func project(coordinator: String?) -> GatewayItem<NessaChannel> {
      GatewayItem(
        gateway: mac,
        value: NessaChannel(
          channelId: "p", name: "App", folder: "/app", coordinatorConversationId: coordinator,
          coordinatorOn: coordinator != nil))
    }
    var paths = HomePaths()
    // An opened Duo has the coordinator's chat beside the list, though no route names it.
    paths[.projects] = [.projectThreads(project(coordinator: "lead"))]
    #expect(paths.holds(chat: chat))
    paths[.projects] = [.channel(project(coordinator: "other"))]
    #expect(!paths.holds(chat: chat))
    // Only the screen knows which chat it shows for a project that names none.
    let unnamed = project(coordinator: nil)
    paths[.projects] = [.channel(unnamed)]
    #expect(!paths.holds(chat: chat))
    paths.note(project: unnamed.id, opensAt: chat)
    #expect(paths.holds(chat: chat) && paths.shownChat(of: .channel(unnamed)) == chat)
    paths[.projects] = [.projectThreads(unnamed)]
    #expect(paths.holds(chat: chat) && paths.shownChat(of: .projectThreads(unnamed)) == nil)
  }

  @Test func perPlaceMemoryRemembersLastOpenedItemPerProjectAndPlace() throws {
    let mac = try #require(GatewayID(rawValue: "mac"))
    let api = GatewayItemID(gateway: mac, raw: "api")
    let ios = GatewayItemID(gateway: mac, raw: "ios")

    let apiFile = NessaRoute.place(.file(project: "api", path: "README.md"), on: mac)
    let apiTerminal = NessaRoute.place(.terminal("term-1"), on: mac)
    let iosFile = NessaRoute.place(.file(project: "ios", path: "App.swift"), on: mac)

    var paths = HomePaths()
    #expect(paths.remembered(for: api, tab: .files) == nil)
    #expect(paths.remembered(for: api, tab: .terminals) == nil)

    paths.remember(apiFile, for: api, tab: .files)
    paths.remember(apiTerminal, for: api, tab: .terminals)
    paths.remember(iosFile, for: ios, tab: .files)

    #expect(paths.remembered(for: api, tab: .files) == apiFile)
    #expect(paths.remembered(for: api, tab: .terminals) == apiTerminal)
    #expect(paths.remembered(for: ios, tab: .files) == iosFile)
    #expect(paths.remembered(for: ios, tab: .terminals) == nil)

    paths.remember(nil, for: api, tab: .files)
    #expect(paths.remembered(for: api, tab: .files) == nil)
    #expect(paths.remembered(for: api, tab: .terminals) == apiTerminal)
  }

  @Test func nonChatProjectPlaceDoesNotForceHoldCoordinatorChat() throws {
    let mac = try #require(GatewayID(rawValue: "mac"))
    let lead = GatewayItemID(gateway: mac, raw: "lead")
    let project = GatewayItem(
      gateway: mac,
      value: NessaChannel(
        channelId: "p", name: "App", folder: "/app", coordinatorConversationId: "lead",
        coordinatorOn: true
      )
    )
    var paths = HomePaths()
    paths[.projects] = [.projectThreads(project)]
    #expect(paths.holds(chat: lead, projectTabs: [project.id: .threads]))
    #expect(!paths.holds(chat: lead, projectTabs: [project.id: .files]))
    #expect(!paths.holds(chat: lead, projectTabs: [project.id: .terminals]))
  }

  @Test func pruningGatewaysClearsAllFourTabsAndPlaceMemory() throws {
    let studio = try #require(GatewayID(rawValue: "studio"))
    let laptop = try #require(GatewayID(rawValue: "laptop"))

    let studioChat = GatewayItemID(gateway: studio, raw: "c1")
    let laptopChat = GatewayItemID(gateway: laptop, raw: "c2")
    let studioProject = GatewayItemID(gateway: studio, raw: "p1")
    let laptopProject = GatewayItemID(gateway: laptop, raw: "p2")

    var paths = HomePaths()
    paths[.today] = [.appearance, .chat(id: studioChat, focusComposer: false)]
    paths[.projects] = [.chat(id: laptopChat, focusComposer: false)]
    paths[.tasks] = [.task(GatewayItemID(gateway: studio, raw: "t1")), .settings]
    paths[.artifacts] = [
      .place(.artifact("a1"), on: studio),
      .place(.artifact("a2"), on: laptop),
    ]
    paths.remember(.place(.file(project: "p1", path: "a.swift"), on: studio), for: studioProject, tab: .files)
    paths.remember(.place(.file(project: "p2", path: "b.swift"), on: laptop), for: laptopProject, tab: .files)

    paths.prune(removing: [studio])

    #expect(paths[.today] == [.appearance])
    #expect(paths[.projects] == [.chat(id: laptopChat, focusComposer: false)])
    #expect(paths[.tasks] == [.settings])
    #expect(paths[.artifacts] == [.place(.artifact("a2"), on: laptop)])
    #expect(paths.remembered(for: studioProject, tab: .files) == nil)
    #expect(
      paths.remembered(for: laptopProject, tab: .files)
        == .place(.file(project: "p2", path: "b.swift"), on: laptop)
    )
  }
}
