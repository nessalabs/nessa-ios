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
}
