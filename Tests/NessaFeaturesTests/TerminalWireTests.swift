import Foundation
import Testing

@testable import NessaFeatures

private func read(_ wire: inout TerminalWire, _ text: String) throws -> TerminalMessage? {
  try wire.read(Data(text.utf8))
}

@Test func aTerminalsMessagesAreReadWithTheirColors() throws {
  var wire = TerminalWire()
  #expect(
    try read(
      &wire,
      #"{"v":1,"type":"ready","cols":4,"rows":2,"palette":{"foreground":null,"background":null,"cursor":null,"indexed":[]}}"#
    )
      == .ready(TerminalFit(cols: 4, rows: 2)))
  #expect(
    try read(&wire, #"{"v":1,"type":"styles","styles":[{"id":5,"fg":[255,0,9],"bold":true}]}"#)
      == nil)
  let frame =
    #"{"v":1,"type":"frame","seq":1,"cursor":{"col":1,"row":0,"visible":true},"rows":[{"y":1,"cells":[["h",1,5],["i",1,5],["",1,0],["",1,0]]}],"total":9,"scrollback":7}"#
  var red = TerminalInk()
  red.foreground = TerminalColor(255, 0, 9)
  red.bold = true
  #expect(
    try read(&wire, frame)
      == .frame(
        cursor: TerminalCursor(column: 1, row: 0), rows: [1: TerminalRow([TerminalRun("hi", red)])],
        kept: TerminalKept(total: 9, above: 7)))
  // The names of styles start over with every ready.
  _ = try read(&wire, #"{"v":1,"type":"ready","cols":4,"rows":2,"palette":{}}"#)
  guard case .frame(_, let rows, _) = try read(&wire, frame) else {
    Issue.record("not a frame")
    return
  }
  #expect(rows[1] == TerminalRow([TerminalRun("hi")]))
}

@Test func modesHistoryAndTheEndAreRead() throws {
  var wire = TerminalWire()
  #expect(
    try read(
      &wire,
      #"{"v":1,"type":"modes","alternate_screen":true,"bracketed_paste":false,"application_cursor":true,"mouse":"none","mouse_encoding":"legacy"}"#
    )
      == .modes(TerminalModes(fullScreen: true, applicationCursor: true)))
  #expect(
    try read(
      &wire,
      #"{"v":1,"type":"history","start":3,"rows":[{"y":3,"cells":[["a",1,0]]}],"total":9,"scrollback":7}"#
    )
      == .history(
        start: 3, rows: [TerminalRow([TerminalRun("a")])], kept: TerminalKept(total: 9, above: 7)))
  #expect(try read(&wire, #"{"v":1,"type":"exit","status":null}"#) == .ended(status: nil))
  #expect(try read(&wire, #"{"v":1,"type":"exit","status":3}"#) == .ended(status: 3))
  #expect(try read(&wire, #"{"v":1,"type":"later"}"#) == nil)
  #expect(throws: WorkRefusal.self) { try read(&wire, #"{"v":1,"type":"error","message":"x"}"#) }
}
