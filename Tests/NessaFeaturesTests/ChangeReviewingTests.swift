import Testing

@testable import NessaFeatures

private func file(_ path: String, new: String = "n") -> ChangedFile {
  ChangedFile(path: path, status: .modified, additions: 1, deletions: 0, oldBlob: "o", newBlob: new)
}

@Test func aReviewedMarkIsForOneDiffInOneRepositoryOnOneComputer() {
  var marks = ReviewMarks()
  marks.set(true, [file("a")], root: "/r", gateway: "g")
  #expect(marks.has(file("a"), root: "/r", gateway: "g"))
  #expect(!marks.has(file("a", new: "n2"), root: "/r", gateway: "g"))
  #expect(!marks.has(file("a"), root: "/other", gateway: "g"))
  #expect(!marks.has(file("a"), root: "/r", gateway: "h"))
  #expect(ReviewMarks(marks.kept) == marks)
  marks.set(false, [file("a")], root: "/r", gateway: "g")
  #expect(marks.kept.isEmpty)
}

@Test func theOldestMarksMakeRoom() {
  var marks = ReviewMarks()
  marks.set(true, (0..<ReviewMarks.limit + 5).map { file("\($0)") }, root: nil, gateway: "g")
  #expect(marks.kept.count == ReviewMarks.limit)
  #expect(!marks.has(file("4"), root: nil, gateway: "g"))
  #expect(marks.has(file("5"), root: nil, gateway: "g"))
}

@Test func filesAreReadByFolderAndTheNextOneComesBackToWhatIsLeft() {
  let order = ReviewOrder([file("a/b.ts"), file("a/b/c.ts"), file("a/d.ts"), file("top")])
  #expect(order.folders.map(\.path) == ["a", "a/b", ""])
  #expect(order.files.map(\.path) == ["a/b.ts", "a/d.ts", "a/b/c.ts", "top"])
  let reviewed: (ChangedFile) -> Bool = { $0.path != "a/d.ts" }
  #expect(order.next(after: "a/b.ts", reviewed: reviewed)?.path == "a/d.ts")
  #expect(order.next(after: "top", reviewed: reviewed)?.path == "a/d.ts")
  #expect(order.next(after: "top", reviewed: { _ in true }) == nil)
  #expect(order.firstOpen(reviewed)?.path == "a/d.ts")
  #expect(order.start(reviewed)?.path == "a/d.ts")
  #expect(order.start { _ in true }?.path == "a/b.ts")
  #expect(ReviewOrder([]).start(reviewed) == nil)
}

@Test func theGuidesLastGroupHoldsWhatNothingNames() {
  let list = ChangeList(state: .ready, files: ["a", "b", "c"].map { file($0) })
  let guide = ChangeGuide(
    title: "", summary: "", points: [], parts: [.init(id: 0, title: "", text: "", files: [.init("a")])],
    smaller: .init(summary: "", groups: [.init(title: "G", files: [.init("b")])], rest: "Other files"))
  #expect(guide.smallerGroups(in: list).map(\.title) == ["G", "Other files"])
  #expect(guide.smallerGroups(in: list).last?.files == [.init("c")])
}

@Test func anExcerptHoldsItsLinesWithWhatWasRemovedAmongThem() async {
  let code = await CodeDocument.change(old: "a\nb\nc\nd\ne", new: "a\nB\nc\nd\ne", path: "x")
  let (part, cut) = code.excerpt(1...3, limit: 10)
  #expect(part.lines.map(\.text) == ["a", "b", "B", "c"])
  #expect(!cut)
  #expect(code.excerpt(nil, limit: 2).cut)
  #expect(code.excerpt(90...99, limit: 10).code.lines.count == code.lines.count)
}

@Test func theGuidesCodeStandsBesideTheWordsOfItsPage() {
  let list = ChangeList(state: .ready, files: ["a", "b"].map { file($0) })
  let guide = ChangeGuide(
    title: "", summary: "", points: [],
    parts: [
      .init(id: 0, title: "One", text: "", files: [.init("a")]),
      .init(id: 1, title: "Two", text: "", files: [.init("b", lines: 1...2)]),
    ], smaller: .init(summary: "", groups: [], rest: "Other files"))
  let pages = GuidePages(guide)
  // The overview has no code of its own, so the first part's waits beside it.
  #expect(pages.code(beside: pages[0]) == .part(0))
  #expect(pages.groups(pages[0], of: guide, in: list).isEmpty)
  #expect(pages.code(beside: pages[2]) == .part(1))
  #expect(pages.groups(pages[2], of: guide, in: list).flatMap(\.files) == [.init("b", lines: 1...2)])
  #expect(pages.code(beside: pages[3]) == .smaller)
  #expect(
    (0..<pages.count).map(pages.onward(from:)) == ["Start", "Next part", "Smaller changes", nil])
}
