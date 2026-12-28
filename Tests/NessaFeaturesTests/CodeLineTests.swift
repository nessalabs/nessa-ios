import Foundation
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
  let same = (1...9).map(String.init).joined(separator: "\n")
  #expect(LineDiff.lines(old: same, new: same).map(\.kind) == [.gap])
}

@Test func aPatchReadsItsNumbersFromEachHunk() {
  let patch = "@@ -1,2 +1,2 @@\n a\n-b\n+c\n@@ -10 +10,2 @@ func x\n d\n+e\n\\ No newline at end of file"
  let lines = LineDiff.lines(patch: patch)
  #expect(lines.map(\.kind) == [.same, .removed, .added, .gap, .same, .added])
  #expect(lines[3].text == "7")
  #expect(lines[5].new == 11)
}

/// Applying what a diff says to the old text must give the new one, whatever the two are.
private func expectRebuilds(_ old: [String], _ new: [String]) {
  let whole = LineDiff.whole(old: old.joined(separator: "\n"), new: new.joined(separator: "\n"))
  #expect(whole.filter { $0.old != nil }.map(\.text) == old)
  #expect(whole.filter { $0.new != nil }.map(\.text) == new)
  #expect(whole.compactMap(\.old) == Array(1...max(old.count, 1)).prefix(old.count).map { $0 })
  #expect(whole.map(\.id) == Array(whole.indices))
}

@Test func everyDiffRebuildsBothVersions() {
  var random = SystemRandomNumberGenerator()
  for _ in 0..<300 {
    let words = ["a", "b", "}", "x1", "x2", "x3", "x4"]
    let old = (0..<Int.random(in: 1...30, using: &random)).map { _ in words.randomElement()! }
    let new = (0..<Int.random(in: 1...30, using: &random)).map { _ in words.randomElement()! }
    expectRebuilds(old, new)
  }
}

@Test func aLargeRewrittenFileIsComparedQuickly() {
  let old = (0..<12_000).map { $0.isMultiple(of: 3) ? "}" : "old \($0)" }
  let new = (0..<12_000).map { $0.isMultiple(of: 3) ? "}" : "new \($0)" }
  let took = ContinuousClock().measure { expectRebuilds(old, new) }
  #expect(took < .seconds(5))
}

@Test func windowsLineEndsSplitAndAreNotShown() {
  #expect(CodeLine.file("a\r\nb\r\n").map(\.text) == ["a", "b"])
  let turned = LineDiff.whole(old: "a\r\n", new: "a\n")
  #expect(turned.map(\.kind) == [.removed, .added])
}

@Test func openingAGapKeepsEveryLinesIdentity() async {
  let old = (1...30).map(String.init).joined(separator: "\n")
  let new = old.replacingOccurrences(of: "15\n", with: "fifteen\n")
  var code = await CodeDocument.change(old: old, new: new, path: "a.txt")
  let changed = code.lines.filter { $0.kind != .same && $0.kind != .gap }.map(\.id)
  #expect(code.lines.first?.kind == .gap)
  code.open(code.lines[0])
  #expect(code.lines.first?.text == "1")
  #expect(code.lines.filter { $0.kind == .gap }.count == 1)
  #expect(code.lines.filter { $0.kind == .added || $0.kind == .removed }.map(\.id) == changed)
  code.reveal(28)
  #expect(code.lines.count == code.whole.count)
  #expect(code.lastNumber == 30)
}

@Test func aPatchsGapsStayClosed() async {
  var code = await CodeDocument.patch("@@ -5,1 +5,2 @@\n let a\n+let b", path: "a.swift")
  #expect(code.lines.map(\.kind) == [.gap, .same, .added])
  #expect(!code.canOpen(code.lines[0]))
  code.reveal(0)
  #expect(code.lines.count == 3)
  #expect(code.pieces(of: code.lines[2]).first == CodePiece(.keyword, "let"))
}

@Test func pickingAcrossAChangeTakesTheNewLines() {
  let lines = LineDiff.whole(old: "a\nb\nc", new: "a\nB\nc")
  let across = CodeLineChoice(from: 2, to: 0, in: lines)
  #expect(across?.side == .new)
  #expect(lines.filter { across?.contains($0) == true }.map(\.text) == ["a", "B"])
  let removed = CodeLineChoice(from: 1, to: 1, in: lines)
  #expect(removed?.side == .old)
  #expect(lines.filter { removed?.contains($0) == true }.map(\.text) == ["b"])
}
