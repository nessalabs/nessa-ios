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
}
