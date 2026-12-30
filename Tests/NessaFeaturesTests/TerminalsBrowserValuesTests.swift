import Foundation
import Testing

@testable import NessaFeatures

@Test func terminalsValuesGroupsRunningAndFinishedWithExitOutcomes() {
  let now = Date(timeIntervalSince1970: 1_700_000_000)
  let terminals: [NessaTerminal] = [
    NessaTerminal(
      id: "t-old-done",
      title: "xcodebuild",
      project: "proj-1",
      folder: "/repo",
      startedAtMs: 1_699_990_000_000,
      running: false,
      exitStatus: 65,
      endedAtMs: 1_699_995_000_000
    ),
    NessaTerminal(
      id: "t-new-done",
      title: "swift test",
      project: "proj-1",
      folder: "/repo",
      startedAtMs: 1_699_996_000_000,
      running: false,
      exitStatus: 0,
      endedAtMs: 1_699_999_000_000
    ),
    NessaTerminal(
      id: "t-running",
      title: "zsh",
      project: "proj-1",
      folder: "/repo",
      startedAtMs: 1_699_998_000_000,
      running: true
    ),
    NessaTerminal(
      id: "t-other-project",
      title: "ignored",
      project: "proj-2",
      folder: "/other",
      startedAtMs: 1_699_999_500_000,
      running: true
    ),
  ]

  let values = TerminalsScreenValues.build(from: terminals, projectID: "proj-1", now: now)

  #expect(values.running.map(\.id) == ["t-running"])
  #expect(values.running.first?.outcomeText == "repo")
  #expect(TerminalRowValue.outcome(for: terminals[2], chat: "Fix sync") == "Fix sync")

  #expect(values.finished.map(\.id) == ["t-new-done", "t-old-done"])
  #expect(values.finished[0].outcomeText == "Ended cleanly")
  #expect(values.finished[1].outcomeText == "Ended with code 65")
}

@Test func aPageOpensInItsOwnTabOnce() {
  var tabs = PageTabList()
  #expect(tabs.show("a") == nil)
  #expect(tabs.show("b") == nil)
  #expect(tabs.show("a") == nil)
  #expect(tabs.addresses == ["a", "b"])
}

@Test func closingATabShowsTheOneAfterItOrTheOneBefore() {
  var tabs = PageTabList()
  for address in ["a", "b", "c"] { _ = tabs.show(address) }
  #expect(tabs.close("b") == "c")
  #expect(tabs.close("c") == "a")
  #expect(tabs.close("a") == nil)
  #expect(tabs.addresses.isEmpty)
}

@Test func tooManyTabsGiveUpTheOneShownLongestAgo() {
  var tabs = PageTabList()
  let first = (0..<PageTabList.kept).map(String.init)
  for address in first { #expect(tabs.show(address) == nil) }
  _ = tabs.show("0")
  #expect(tabs.show("new") == "1")
  #expect(tabs.addresses == first.filter { $0 != "1" } + ["new"])
}

@Test func aNewTabBecomesTheAddressTypedInIt() {
  var tabs = PageTabList()
  for address in ["a", ""] { _ = tabs.show(address) }
  tabs.move("", to: "b")
  #expect(tabs.addresses == ["a", "b"])
  tabs.move("b", to: "a")
  #expect(tabs.addresses == ["a", "b"])
}

@Test func browserScreenValuesSplitsOpenAndVisitedPages() {
  let entries: [BrowserPageEntry] = [
    .init(id: "1", title: "App Preview", address: "http://localhost:3000", open: true, visitedAtMs: 1_700_000_000_000),
    .init(id: "2", title: "Swift Docs", address: "https://swift.org/documentation", open: false, visitedAtMs: 1_699_990_000_000),
  ]

  let all = BrowserScreenValues.build(
    from: entries, now: Date(timeIntervalSince1970: 1_700_000_000))
  // How long ago, as in every other list.
  #expect(all.visitedPages.map(\.timeText) == ["2h"])
  #expect(all.openPages.map(\.id) == ["1"])
  #expect(all.visitedPages.map(\.id) == ["2"])

  let filtered = BrowserScreenValues.build(from: entries, matching: "localhost")
  #expect(filtered.openPages.map(\.id) == ["1"])
  #expect(filtered.visitedPages.isEmpty)
}
