import Testing

@testable import NessaFeatures

private func folder(_ path: String) -> ProjectFile { ProjectFile(path: path, kind: .folder) }
private func file(_ path: String) -> ProjectFile { ProjectFile(path: path, kind: .file) }
private func ids(_ tree: ProjectFileTree) -> [String] { tree.rows.map(\.id) }

private func opened() -> ProjectFileTree {
  var tree = ProjectFileTree()
  _ = tree.begin("")
  tree.took(WorkPage(items: [folder("src"), file("a.md")]), of: "", after: nil)
  return tree
}

@Test func anOpenedFolderShowsWhatItHoldsUnderIt() {
  var tree = opened()
  let needsRead = tree.toggle("src")
  #expect(needsRead)
  let begun = tree.begin("src")
  #expect(begun)
  #expect(tree.rows.map(\.kind)[1] == .reading)
  tree.took(WorkPage(items: [file("src/b.ts")]), of: "src", after: nil)
  #expect(ids(tree) == ["src", "src/b.ts", "a.md"])
  #expect(tree.rows.map(\.depth) == [0, 1, 0])
  #expect(tree.shown == ["", "src"])
}

@Test func aFolderClosedAndOpenedAgainIsNotReadAgain() {
  var tree = opened()
  _ = tree.toggle("src")
  _ = tree.begin("src")
  tree.took(WorkPage(items: []), of: "src", after: nil)
  let needsRead3 = tree.toggle("src")
  #expect(!needsRead3)
  #expect(ids(tree) == ["src", "a.md"])
  let needsRead4 = tree.toggle("src")
  #expect(!needsRead4)
  #expect(tree.rows[1].kind == .empty)
}

@Test func aFolderIsReadOnceAtATime() {
  var tree = ProjectFileTree()
  let begun5 = tree.begin("")
  #expect(begun5)
  let begun6 = tree.begin("")
  #expect(!begun6)
  tree.dropped("")
  let begun7 = tree.begin("")
  #expect(begun7)
}

@Test func aLongFolderGoesOnWhereItsLastPartEnded() {
  var tree = ProjectFileTree()
  tree.took(WorkPage(items: [file("a")], next: "1"), of: "", after: nil)
  #expect(tree.rows.last?.kind == .more)
  tree.took(WorkPage(items: [file("a"), file("b")], next: nil), of: "", after: "1")
  #expect(ids(tree) == ["a", "b"])
  tree.took(WorkPage(items: [file("c")]), of: "", after: "1")
  #expect(ids(tree) == ["a", "b"], "a part asked for before the folder was read again is let go")
}

@Test func aFailedRefreshKeepsWhatWasReadAndAFailedFirstReadSaysWhy() {
  var tree = opened()
  tree.failed("No", of: "")
  #expect(ids(tree) == ["src", "a.md"])
  _ = tree.toggle("src")
  tree.failed("No", of: "src")
  #expect(tree.rows[1].kind == .failed("No"))
}

@Test func aFolderThatIsGoneTakesItsRowsWithIt() {
  var tree = opened()
  _ = tree.toggle("src")
  tree.took(WorkPage(items: [file("src/b.ts")]), of: "src", after: nil)
  tree.took(WorkPage(items: [file("a.md")]), of: "", after: nil)
  #expect(ids(tree) == ["a.md"])
  #expect(tree.shown == [""])
}
