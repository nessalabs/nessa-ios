import Testing

@testable import NessaFeatures

@Test func keysFollowWhatTheProgramAskedFor() {
  #expect(TerminalInput.key(.up, modes: TerminalModes()) == "\u{1B}[A")
  #expect(TerminalInput.key(.down, modes: TerminalModes(applicationCursor: true)) == "\u{1B}OB")
  #expect(TerminalInput.key(.interrupt, modes: TerminalModes()) == "\u{3}")
}

@Test func aCommandIsSentAsItWasMeant() {
  let modes = TerminalModes(bracketedPaste: true)
  #expect(
    TerminalInput.text("echo \u{201C}it\u{2019}s\u{201D} \u{2014}host", modes: modes)
      == "echo \"it's\" --host")
  #expect(TerminalInput.text("a\nb", modes: modes) == "\u{1B}[200~a\rb\u{1B}[201~")
  #expect(TerminalInput.text("a\nb", modes: TerminalModes()) == "a\rb")
  #expect(TerminalInput.text("a\n\u{1B}[201~b", modes: modes) == "\u{1B}[200~a\r[201~b\u{1B}[201~")
}

@Test func controlTakesTheLetterTypedAfterIt() {
  #expect(TerminalInput.control("c") == "\u{3}")
  #expect(TerminalInput.control("R") == "\u{12}")
  #expect(TerminalInput.control("[") == "\u{1B}")
  #expect(TerminalInput.control("5") == nil)
  #expect(TerminalInput.control("é") == nil)
  #expect(TerminalInput.typed("abxc", since: "abc") == "x")
  #expect(TerminalInput.typed("abcc", since: "abc") == "c")
  #expect(TerminalInput.typed("abcde", since: "abc") == nil)
}

@Test func aProjectListsItsOwnTerminalsNewestFirst() {
  func terminal(
    _ id: String, project: String? = nil, chat: String? = nil, at: Double, ended: Double? = nil
  )
    -> NessaTerminal
  {
    NessaTerminal(
      id: id, title: id, project: project, chat: chat, folder: "", runsOn: "", startedAtMs: at,
      running: ended == nil, endedAtMs: ended)
  }
  let groups = TerminalGroups(
    [
      terminal("old", project: "p", at: 1), terminal("new", chat: "c", at: 2),
      terminal("other", project: "q", chat: "c", at: 3), terminal("none", at: 4),
      terminal("late", project: "p", at: 0, ended: 9),
      terminal("early", project: "p", at: 5, ended: 6),
    ], of: "p", chats: ["c"])
  #expect(groups.running.map(\.id) == ["new", "old"])
  #expect(groups.finished.map(\.id) == ["late", "early"])
}

@Test func commandsRunBeforeAreOfferedOnceNewestFirst() {
  var history = CommandHistory()
  for command in ["pnpm test panes", "pnpm test gateway", "ls", "pnpm test panes", " ", "a\nb"] {
    history.ran(command)
  }
  #expect(history.commands == ["pnpm test panes", "ls", "pnpm test gateway"])
  #expect(history.starting(with: "pnpm te") == ["pnpm test panes", "pnpm test gateway"])
  #expect(history.starting(with: "ls").isEmpty)
  #expect(history.starting(with: " ").isEmpty)
}

private func written(_ texts: [String], cursor: TerminalCursor, above: Int = 0) -> TerminalMessage {
  .frame(
    cursor: cursor,
    rows: Dictionary(
      uniqueKeysWithValues: texts.enumerated().map { ($0, TerminalRow([TerminalRun($1)])) }),
    kept: TerminalKept(total: above + texts.count, above: above))
}

@Test func onlyWhatTheTerminalWroteWhereItWasTypedCounts() {
  var display = TerminalDisplay()
  display.take(.ready(TerminalFit(cols: 8, rows: 3)))
  display.take(written(["$", "", ""], cursor: TerminalCursor(column: 2, row: 0)))
  let command = display.typingPlace
  display.take(written(["$ pnpm t", "est", ""], cursor: TerminalCursor(column: 0, row: 2)))
  #expect(display.wrote("pnpm test", at: command))
  #expect(!display.wrote("est", at: command))

  // A password that stands on the screen already, and at the start of what is written next.
  display.take(written(["admin@a", "Code:", ""], cursor: TerminalCursor(column: 6, row: 1)))
  let password = display.typingPlace
  display.take(written(["admin@a", "Code:", "admin in"], cursor: TerminalCursor(column: 8, row: 2)))
  #expect(!display.wrote("admin", at: password))
}

@Test func whatWasTypedIsFoundAfterItMovedUp() {
  var display = TerminalDisplay()
  display.take(.ready(TerminalFit(cols: 8, rows: 2)))
  display.take(written(["a", "$"], cursor: TerminalCursor(column: 2, row: 1)))
  let place = display.typingPlace
  display.take(written(["$ ls", "b"], cursor: TerminalCursor(column: 1, row: 1), above: 1))
  #expect(display.wrote("ls", at: place))
}
