import Testing

@testable import NessaFeatures

private let old = "a\nb\nc\nd"
private let new = "a\nB\nB2\nc\nd"

private func note(_ from: Int, _ to: Int, _ text: String = "Why?") throws -> ChangeNote {
  let whole = LineDiff.whole(old: old, new: new)
  let choice = try #require(CodeLineChoice(from: from, to: to, in: whole))
  return try #require(ChangeNote(on: choice, of: whole, path: "src/a.ts", text: text))
}

@Test func aNoteSaysWhichLinesItIsOn() throws {
  // a, -b, +B, +B2, c, d
  #expect(try note(2, 3).lines == "lines 2 to 3")
  #expect(try note(1, 1).lines == "removed line 2")
  #expect(try note(0, 2).quote == ["a", "B"])
}

@Test func aNoteFollowsItsLinesWhenTheFileChanges() throws {
  let note = try note(2, 3)
  let moved = LineDiff.whole(old: old, new: "top\na\nB\nB2\nc\nd")
  let place = try #require(note.place(in: moved))
  #expect(moved.filter(place.contains).map(\.text) == ["B", "B2"])
  #expect(note.place(in: LineDiff.whole(old: old, new: "a\nB\nc")) == nil)
  #expect(note.place(in: []) == nil)
}

@Test func aNoteOnRepeatedLinesStaysWithTheNearest() throws {
  let whole = CodeLine.file("}\nx\n}\ny\n}")
  let choice = try #require(CodeLineChoice(from: 2, to: 2, in: whole))
  let note = try #require(ChangeNote(on: choice, of: whole, path: "a"))
  #expect(note.place(in: CodeLine.file("new\n}\nx\n}\ny\n}"))?.ids == 1...1)
  #expect(note.place(in: whole)?.ids == 2...2)
}

@Test func aNoteOnRemovedLinesIsNotFoundInLinesThatStayed() throws {
  let note = try note(1, 1)
  #expect(note.place(in: LineDiff.whole(old: old, new: old)) == nil)
}

@Test func theMessageHoldsTheWordsAndEachNoteWithItsLines() throws {
  let text = ChangeNotesMessage.text([try note(2, 3), try note(1, 1, "  ")], words: " Nearly there. ")
  #expect(
    text == """
      Nearly there.

      `src/a.ts`, lines 2 to 3:
      ```
      B
      B2
      ```
      Why?
      """)
}

@Test func aQuoteIsFencedPastItsOwnTicksAndCutWhenLong() throws {
  let whole = CodeLine.file("```\n" + (1...20).map(String.init).joined(separator: "\n"))
  let choice = try #require(CodeLineChoice(from: 0, to: 20, in: whole))
  let note = try #require(ChangeNote(on: choice, of: whole, path: "a.md", text: "Shorter"))
  let text = ChangeNotesMessage.text([note])
  #expect(text.contains("\n````\n```\n1\n"))
  #expect(text.contains("\n11\n…\n````\nShorter"))
}
