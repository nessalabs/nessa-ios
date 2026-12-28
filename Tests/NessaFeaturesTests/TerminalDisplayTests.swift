import Foundation
import Testing

@testable import NessaFeatures

private func row(_ text: String) -> TerminalRow { TerminalRow([TerminalRun(text)]) }
private func rows(_ numbers: Range<Int>) -> [TerminalRow] { numbers.map { row("\($0)") } }

/// A terminal that printed the numbers up to `count` on a screen of three rows.
private func frame(
  upTo count: Int, cursor: TerminalCursor = TerminalCursor(column: 0, row: 2, visible: false)
)
  -> TerminalMessage
{
  let above = max(0, count - 3)
  return .frame(
    cursor: cursor,
    rows: Dictionary(uniqueKeysWithValues: (above..<count).map { ($0 - above, row("\($0)")) }),
    kept: TerminalKept(total: count, above: above))
}
private func shown(_ messages: TerminalMessage...) -> TerminalDisplay {
  var display = TerminalDisplay()
  display.take(.ready(TerminalFit(cols: 20, rows: 3)))
  for message in messages { display.take(message) }
  return display
}
private func answer(_ display: inout TerminalDisplay, _ range: Range<Int>, upTo count: Int) {
  display.take(
    .history(
      start: range.lowerBound, rows: rows(range), kept: TerminalKept(total: count, above: count - 3)
    ))
}

@Test func aScreenIsShownWithoutItsEmptyFoot() {
  let display = shown(
    .frame(
      cursor: TerminalCursor(column: 2, row: 1), rows: [0: row("$ ls")],
      kept: TerminalKept(total: 3, above: 0)))
  #expect(display.lines().map(\.row.text) == ["$ ls", "   "])
  #expect(display.text == "$ ls")
}

@Test func rowsThatLeftTheScreenAreReadAndKeepTheirNames() {
  var display = shown(frame(upTo: 3))
  let before = display.lines()
  #expect(display.nextRead(earlier: false) == nil)
  display.take(frame(upTo: 5))
  #expect(display.nextRead(earlier: false) == 0..<2)
  #expect(display.nextRead(earlier: false) == nil, "one read at a time")
  answer(&display, 0..<2, upTo: 5)
  #expect(display.lines().map(\.row.text) == ["0", "1", "2", "3", "4"])
  #expect(Array(display.lines().prefix(3)) == before)
}

@Test func openingALongTerminalReadsItsNewestPageAndEarlierOnesWhenAsked() {
  var display = shown(frame(upTo: 1003))
  #expect(display.nextRead(earlier: false) == 800..<1000)
  answer(&display, 800..<1000, upTo: 1003)
  #expect(display.nextRead(earlier: false) == nil)
  #expect(display.nextRead(earlier: true) == 600..<800)
  // Long rows: only the start of what was asked fits, so a smaller page is asked instead.
  answer(&display, 600..<650, upTo: 1003)
  #expect(display.lines().first?.row.text == "800")
  #expect(display.nextRead(earlier: true) == 750..<800)
  answer(&display, 750..<800, upTo: 1003)
  #expect(display.lines().map(\.row.text) == (750..<1003).map(String.init))
  #expect(Set(display.lines().map(\.id)).count == 253)
}

@Test func aReadThatFailedIsAskedAgain() {
  var display = shown(frame(upTo: 5))
  #expect(display.nextRead(earlier: false) == 0..<2)
  display.readFailed()
  #expect(display.nextRead(earlier: false) == 0..<2)
}

@Test func droppedOrResizedRowsStartOverUnderNewNames() {
  var display = shown(frame(upTo: 50))
  _ = display.nextRead(earlier: false)
  answer(&display, 0..<47, upTo: 50)
  let named = display.numbering
  display.take(frame(upTo: 10))
  #expect(display.numbering != named)
  #expect(display.lines().map(\.row.text) == ["7", "8", "9"])
  #expect(display.nextRead(earlier: false) == 0..<7)
  // The answer to a read from before the size changed is not taken.
  display.take(.ready(TerminalFit(cols: 40, rows: 3)))
  answer(&display, 0..<7, upTo: 10)
  #expect(display.lines().count == 3)
}

@Test func muchOutputAtOnceSkipsToTheNewestPage() {
  var display = shown(frame(upTo: 3))
  display.take(frame(upTo: 5003))
  #expect(display.nextRead(earlier: false) == 4800..<5000)
}

@Test func aFullScreenProgramShowsItsScreenAloneAndLeavesTheRest() {
  var display = shown(frame(upTo: 5))
  _ = display.nextRead(earlier: false)
  answer(&display, 0..<2, upTo: 5)
  display.take(.modes(TerminalModes(fullScreen: true)))
  display.take(
    .frame(
      cursor: TerminalCursor(column: 0, row: 0, visible: false),
      rows: [0: row("vim"), 1: .empty, 2: .empty], kept: TerminalKept(total: 3, above: 0)))
  #expect(display.lines().map(\.row.text) == ["vim"])
  #expect(display.nextRead(earlier: true) == nil)
  display.take(.modes(TerminalModes()))
  display.take(frame(upTo: 5))
  #expect(display.lines().map(\.row.text) == ["0", "1", "2", "3", "4"])
}

@Test func aFullScreenProgramNamesTheLineItWorksOn() {
  let cursor = TerminalCursor(column: 0, row: 1)
  var display = shown(frame(upTo: 3, cursor: cursor))
  #expect(display.workedLine == nil)
  display.take(.modes(TerminalModes(fullScreen: true)))
  #expect(display.workedLine == display.lines()[1].id)
  display.take(frame(upTo: 3))
  #expect(display.workedLine == nil)
}

@Test func anEndedTerminalHasNoCursor() {
  var display = shown(frame(upTo: 1, cursor: TerminalCursor(column: 1, row: 1)))
  display.take(.ended(status: 2))
  #expect(display.ended && display.exitStatus == 2)
  #expect(display.lines().map(\.row.text) == ["0"])
}

@Test func someoneReadingBackKeepsTheirPlace() {
  var display = shown(frame(upTo: 303))
  _ = display.nextRead(earlier: false)
  answer(&display, 100..<300, upTo: 303)
  let reading = display.lines()
  display.take(frame(upTo: 310))
  #expect(reading.keepingPlace(in: display.lines()) == reading)
  _ = display.nextRead(earlier: false)
  answer(&display, 300..<307, upTo: 310)
  _ = display.nextRead(earlier: true)
  answer(&display, 0..<100, upTo: 310)
  let kept = reading.keepingPlace(in: display.lines())
  #expect(kept.map(\.row.text) == (0..<303).map(String.init))
  display.take(frame(upTo: 4))
  #expect(kept.keepingPlace(in: display.lines()) == kept)
}

@Test func theCursorStandsOnItsColumnBesideWideCharacters() {
  let cells = [
    TerminalCell("你", width: 2), TerminalCell("", width: 0), TerminalCell("a"), TerminalCell("b"),
    TerminalCell(""), TerminalCell(" "),
  ]
  let text = TerminalRow(cells: cells)
  #expect(text.text == "你ab")
  let marked = text.showingCursor(at: 2)
  #expect(marked.runs.first { $0.ink.inverse }?.text == "a")
  #expect(text.showingCursor(at: 0).runs.first == TerminalRun("你", marked.runs[1].ink))
  #expect(text.showingCursor(at: 6).text == "你ab   ".dropLast(0))
}

@Test func aLongFollowLetsGoOfItsOldestRows() {
  var display = shown(frame(upTo: 53))
  _ = display.nextRead(earlier: false)
  answer(&display, 0..<50, upTo: 53)
  display.letGo(over: 50, keeping: 10)
  #expect(display.lines().count == 53)
  display.letGo(over: 40, keeping: 10)
  #expect(display.lines().map(\.row.text) == (40..<53).map(String.init))
  #expect(display.nextRead(earlier: true) == 0..<40)
}

@Test func addressesInARowAreFound() {
  func links(_ text: String) -> [String] { row(text).links.map(\.url.absoluteString) }
  #expect(links("Local   http://localhost:5173/") == ["http://localhost:5173/"])
  #expect(
    links("(see https://a.dev/b_(c)). and https://d.dev, ok") == [
      "https://a.dev/b_(c)", "https://d.dev",
    ])
  #expect(links("file:///etc and http://") == [])
  #expect(row("a http://b.c").links.first?.place == 2..<12)
}
