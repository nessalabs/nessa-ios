import Testing

@testable import NessaFeatures

@Test func aFileReadWholeIsNumberedFromOneWithoutAnEmptyLastLine() {
  let lines = CodeLine.file("a\n\nb\n")
  #expect(lines.map(\.text) == ["a", "", "b"])
  #expect(lines.map(\.new) == [1, 2, 3])
  #expect(CodeLine.file("").isEmpty)
}

@Test func aDiffKeepsChangedLinesTheirNeighboursAndCountsTheRest() {
  let old = (1...20).map(String.init).joined(separator: "\n")
  let new = old.replacingOccurrences(of: "10\n", with: "ten\n")
  let lines = LineDiff.lines(old: old, new: new, context: 2)
  #expect(lines.map(\.kind) == [.gap, .same, .same, .removed, .added, .same, .same, .gap])
  #expect(lines.map(\.text) == ["7", "8", "9", "10", "ten", "11", "12", "8"])
  #expect(lines[3].old == 10 && lines[3].new == nil)
  #expect(lines[4].new == 10 && lines[4].old == nil)
}

@Test func anAddedAndADeletedFileAreAllOneKind() {
  #expect(LineDiff.lines(old: "", new: "a\nb").map(\.kind) == [.added, .added])
  #expect(LineDiff.lines(old: "a\nb", new: "").map(\.kind) == [.removed, .removed])
  #expect(LineDiff.lines(old: "a", new: "a").map(\.kind) == [.gap])
}

@Test func aPatchReadsItsNumbersFromEachHunk() {
  let patch = "@@ -1,2 +1,2 @@\n a\n-b\n+c\n@@ -10 +10,2 @@ func x\n d\n+e\n\\ No newline at end of file"
  let lines = LineDiff.lines(patch: patch)
  #expect(lines.map(\.kind) == [.same, .removed, .added, .gap, .same, .added])
  #expect(lines[3].text == "7")
  #expect(lines[5].new == 11)
}
