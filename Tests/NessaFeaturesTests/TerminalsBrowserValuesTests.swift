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
  #expect(values.running.first?.outcomeText == "Running")

  #expect(values.finished.map(\.id) == ["t-new-done", "t-old-done"])
  #expect(values.finished[0].outcomeText == "Ended cleanly")
  #expect(values.finished[1].outcomeText == "Ended with code 65")
}

@Test func terminalCommandRecorderNeverSavesPasswordsOrHiddenInputs() {
  var recorder = TerminalCommandRecorder()

  // Normal echoed command IS saved.
  let savedNormal = recorder.recordIfSafe("swift test", wasEchoed: true)
  #expect(savedNormal)
  #expect(recorder.history.commands == ["swift test"])

  // Password typed with terminal echo disabled is NEVER saved.
  let savedPasswordNoEcho = recorder.recordIfSafe("s3cr3t-passphrase!", wasEchoed: false)
  #expect(!savedPasswordNoEcho)
  #expect(!recorder.history.commands.contains("s3cr3t-passphrase!"))

  // Input flagged as hidden/password prompt is NEVER saved even if echoed.
  let savedHiddenInput = recorder.recordIfSafe("token-12345", wasEchoed: true, isHiddenInput: true)
  #expect(!savedHiddenInput)
  #expect(!recorder.history.commands.contains("token-12345"))

  // Empty and multiline inputs are ignored.
  #expect(!recorder.recordIfSafe("   ", wasEchoed: true))
  #expect(!recorder.recordIfSafe("line1\nline2", wasEchoed: true))
  #expect(recorder.history.commands == ["swift test"])
}

@Test func browserTabsStateSupportsMultiTabLifecycleAndExpandedMode() {
  var state = BrowserTabsState()
  #expect(state.tabs.isEmpty)
  #expect(state.activeTab == nil)

  // Cannot expand when no tab is open.
  state.setExpanded(true)
  #expect(!state.isExpanded)

  // Open two tabs.
  let first = state.open(address: "http://localhost:3000", title: "Localhost", id: "tab-1")
  let second = state.open(address: "https://github.com/nessalabs/nessa-ios", title: "GitHub", id: "tab-2")
  #expect(state.tabs.count == 2)
  #expect(state.activeTabID == second.id)

  // Re-opening an already open address activates the existing tab without duplicating.
  let reopened = state.open(address: "http://localhost:3000")
  #expect(reopened.id == first.id)
  #expect(state.tabs.count == 2)
  #expect(state.activeTabID == first.id)

  // Expand full-screen browser mode.
  state.setExpanded(true)
  #expect(state.isExpanded)

  // Closing the active tab selects the remaining tab and preserves expanded mode.
  state.close(first.id)
  #expect(state.tabs.count == 1)
  #expect(state.activeTabID == second.id)
  #expect(state.isExpanded)

  // Closing the last tab clears activeTab and exits expanded mode.
  state.close(second.id)
  #expect(state.tabs.isEmpty)
  #expect(state.activeTab == nil)
  #expect(!state.isExpanded)
}

@Test func browserScreenValuesSplitsOpenAndVisitedPages() {
  let entries: [BrowserPageEntry] = [
    .init(id: "1", title: "App Preview", address: "http://localhost:3000", open: true, visitedAtMs: 1_700_000_000_000),
    .init(id: "2", title: "Swift Docs", address: "https://swift.org/documentation", open: false, visitedAtMs: 1_699_990_000_000),
  ]

  let all = BrowserScreenValues.build(from: entries)
  #expect(all.openPages.map(\.id) == ["1"])
  #expect(all.visitedPages.map(\.id) == ["2"])

  let filtered = BrowserScreenValues.build(from: entries, matching: "localhost")
  #expect(filtered.openPages.map(\.id) == ["1"])
  #expect(filtered.visitedPages.isEmpty)
}
