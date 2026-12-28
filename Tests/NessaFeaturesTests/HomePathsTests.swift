import Testing

@testable import NessaFeatures

struct HomePathsTests {
  @Test func eachTabKeepsItsOwnPath() {
    var paths = HomePaths()
    paths[.chat] = [.agents]
    paths[.projects] = [.decisions, .settings]
    #expect(paths.active == [.agents])
    paths.tab = .projects
    #expect(paths.active == [.decisions, .settings])
    #expect(paths.all == [.agents, .decisions, .settings])
  }

  @Test func onlyTheScreenOnTopIsReplacedOrTakenAway() {
    var paths = HomePaths()
    paths[.chat] = [.settings, .account]
    paths.replaceTop(.settings, with: .about, in: .chat)
    #expect(paths[.chat] == [.settings, .account])
    paths.replaceTop(.account, with: .about, in: .chat)
    #expect(paths[.chat] == [.settings, .about])
    paths.replaceTop(.about, with: nil, in: .chat)
    #expect(paths[.chat] == [.settings])
    paths.removeLast(in: .chat)
    paths.removeLast(in: .chat)
    #expect(paths[.chat].isEmpty)
  }

  @Test func aChatIsHeldWhileEitherTabHasIt() throws {
    let chat = GatewayItemID(gateway: try #require(GatewayID(rawValue: "mac")), raw: "a")
    var paths = HomePaths()
    #expect(!paths.holds(chat: chat))
    paths[.chat] = [.chat(id: chat, focusComposer: false), .settings]
    paths.tab = .projects
    #expect(paths.holds(chat: chat))
    paths[.chat] = []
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
}
