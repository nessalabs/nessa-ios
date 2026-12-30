import Foundation
import Testing

@testable import NessaFeatures

@Test func matchesAreGroupedByFileInTheOrderFound() {
  let groups = FileMatchGroup.groups([
    FileMatch(path: "b.ts"), FileMatch(path: "a.ts", line: 3, text: "x"),
    FileMatch(path: "b.ts", line: 1, text: "y"), FileMatch(path: "a.ts", line: 9, text: "z"),
  ])
  #expect(groups.map(\.path) == ["b.ts", "a.ts"])
  #expect(groups.map { $0.lines.compactMap(\.line) } == [[1], [3, 9]])
}

@Test func aSecondTapStretchesTheChoiceAndOneInsideStartsOver() {
  var choice = LineChoice()
  choice.tap(9)
  #expect(choice.name == "line 9")
  choice.tap(14)
  #expect(choice.name == "lines 9 to 14")
  choice.tap(5)
  #expect(choice.lines == 5...14)
  choice.tap(8)
  #expect(choice.lines == 8...8)
  choice.tap(8)
  #expect(choice.lines == nil && choice.lit == nil)
}

@Test func theLitLinesAreTheOnesPicked() {
  var choice = LineChoice(2)
  choice.tap(3)
  let lines = CodeLine.file("a\nb\nc\nd")
  #expect(lines.filter { choice.lit?.contains($0) == true }.map(\.text) == ["b", "c"])
}

@Test func findingStartsWhereTheReaderIsAndGoesRoundTheEnds() {
  let lines = CodeLine.file("Pane\nx\npane\ny\npäne")
  var find = FileFind("pane", in: lines, near: 1)
  #expect(find.found == [0, 2, 4])
  #expect(find.line == 2)
  find.move(1)
  find.move(1)
  #expect(find.line == 0)
  find.move(-1)
  #expect(find.line == 4)
  var none = FileFind("zebra", in: lines)
  none.move(1)
  #expect(none.line == nil)
  #expect(FileFind("", in: lines).found.isEmpty)
  #expect(FileFind.places(of: "cafe", in: "Café, cafe") == [0..<4, 6..<10])
  #expect(FileFind.places(of: "aa", in: "aaa") == [0..<2])
  #expect(FileFind.places(of: "", in: "a").isEmpty)
}

@Test func foundWordsAreMarkedWhereTheLineDrawsThem() async throws {
  let long = String(repeating: "a", count: 2_100) + "let"
  let document = await CodeDocument.file("\tlet value\n\(long)", path: "a.txt")
  let lines = document.lines
  let tabbed = document.pieces(of: lines[0])
  #expect(CodeDocument.places(of: "let", in: tabbed) == [2..<5])
  #expect(CodeDocument.places(of: "\tlet", in: tabbed) == [0..<5])
  #expect(CodeDocument.places(of: "let", in: document.pieces(of: lines[1])).isEmpty)
}

@Test func aQuestionNamesTheFileAndQuotesFewLines() {
  let lines = CodeLine.file("a\n```\nc")
  var choice = LineChoice(1)
  choice.tap(2)
  #expect(
    FileQuestion.text("Why?", path: "x.md", choice: choice, lines: lines)
      == "In `x.md`, lines 1 to 2:\n\n````\na\n```\n````\n\nWhy?")
  #expect(FileQuestion.text("Why?", path: "x.md") == "In `x.md`:\n\nWhy?")
  var many = LineChoice(1)
  many.tap(200)
  let long = CodeLine.file((1...200).map(String.init).joined(separator: "\n"))
  #expect(
    FileQuestion.text("Why?", path: "x", choice: many, lines: long)
      == "In `x`, lines 1 to 200:\n\nWhy?")
}

/// A port that only gives a file.
private protocol OneFile: ProjectFilesGateway {}
extension OneFile {
  func files(in project: String, at path: String, after: String?) -> WorkPage<ProjectFile> {
    WorkPage(items: [])
  }
  func search(_ words: String, in project: String) -> (matches: [FileMatch], cut: Bool) {
    ([], false)
  }
  func repository(of project: String) -> ProjectRepository {
    ProjectRepository(branch: nil, name: nil)
  }
}

/// Gives a file in parts of `part` bytes, and changes it before the reads in `changes`.
private actor PartedFile: OneFile {
  private var text: String
  private let part: Int
  private var changes: [Int: String]
  private var version = 1
  private(set) var reads = 0
  init(_ text: String, part: Int, changes: [Int: String] = [:]) {
    self.text = text
    self.part = part
    self.changes = changes
  }
  func read(_ path: String, in project: String, from offset: Int) -> ProjectFilePart {
    reads += 1
    if let change = changes.removeValue(forKey: reads) {
      text = change
      version += 1
    }
    let data = Data(text.utf8)
    return .bytes(
      Data(data.dropFirst(offset).prefix(part)), size: data.count, version: String(version))
  }
}

@Test func aFileInPartsIsPutTogetherInOrder() async throws {
  let text = (0..<900).map { "line \($0) ü\n" }.joined()
  let port = PartedFile(text, part: 100)
  let outcome = try await ProjectFileReader(port: port, project: "p").read("a")
  #expect(outcome == .text(text, cut: false))
  #expect(await port.reads == (text.utf8.count + 99) / 100)
}

@Test func aFileChangedWhileItIsReadIsReadAgainWhole() async throws {
  let old = String(repeating: "a", count: 250)
  let new = String(repeating: "b", count: 330)
  let port = PartedFile(old, part: 100, changes: [2: new])
  let outcome = try await ProjectFileReader(port: port, project: "p").read("a")
  #expect(outcome == .text(new, cut: false))
}

@Test func aFileThatNeverStandsStillIsGivenUpOn() async {
  let texts = Dictionary(
    uniqueKeysWithValues: (1...40).map { ($0, String(repeating: "\($0 % 10)", count: 250)) })
  let port = PartedFile("", part: 100, changes: texts)
  await #expect(throws: WorkRefusal(code: "file_keeps_changing")) {
    try await ProjectFileReader(port: port, project: "p").read("a")
  }
}

@Test func aVeryLongFileIsCutAtALineEndAndNoFurtherRead() async throws {
  let line = String(repeating: "x", count: 1023) + "\n"
  let text = String(repeating: line, count: 1100) + "end"
  let port = PartedFile(text, part: 32 * 1024)
  guard
    case .text(let shown, cut: true) = try await ProjectFileReader(port: port, project: "p").read("a")
  else {
    Issue.record("not cut")
    return
  }
  #expect(shown.utf8.count == ProjectFileReader.maximumBytes - 1)
  #expect(await port.reads == 32)
}

@Test func bytesThatAreNoTextAreSaidToBeBinary() async throws {
  let port = PartedFile(String(repeating: "\0", count: 50), part: 100)
  #expect(try await ProjectFileReader(port: port, project: "p").read("a") == .binary(size: 50))
  let empty = PartedFile("", part: 100)
  #expect(try await ProjectFileReader(port: empty, project: "p").read("a") == .text("", cut: false))
}

/// Gives one answer after another for the same file.
private actor ChangingFile: OneFile {
  private var answers: [ProjectFilePart]
  init(_ answers: [ProjectFilePart]) { self.answers = answers }
  func read(_ path: String, in project: String, from offset: Int) -> ProjectFilePart {
    answers.count > 1 ? answers.removeFirst() : answers[0]
  }
}

@MainActor @Test(arguments: [
  ProjectFilePart.missing, .binary(size: 4), .bytes(Data(), size: 0, version: "2"),
])
func nothingOfAFilesOldTextIsKeptOnceItHasNone(_ next: ProjectFilePart) async throws {
  let old = Data("a\nb".utf8)
  let model = FileModel(
    port: ChangingFile([.bytes(old, size: old.count, version: "1"), next]), project: "p",
    path: "a.swift", line: 2)
  await model.load()
  #expect(model.copied == "b")
  model.toggleFind()
  await model.load()
  #expect(model.code == nil && model.copied.isEmpty)
  #expect(model.choice.lines == nil && !model.finding)
}

@MainActor @Test func anOpenFileStaysAsItWasReadUntilItIsGoneBackFrom() throws {
  let mac = try #require(GatewayID(rawValue: "mac"))
  let project = GatewayItemID(gateway: mac, raw: "p")
  let route = NessaRoute.place(.file(project: "p", path: "README.md"), on: mac)
  let files = OpenFiles()
  func file() -> FileModel { files.file("README.md", of: "p", at: nil, on: mac, port: nil) }
  func write() {
    file().asSource = true
    file().composer.text = "Why"
  }
  var isAsWritten: Bool { file().asSource && file().composer.text == "Why" }
  var paths = HomePaths()
  func move(wide: Bool, _ change: (inout HomePaths) -> Void) {
    let old = paths
    change(&paths)
    files.keep(paths.kept(since: old, wide: wide))
  }

  // Folding makes the screen anew, and with it asks for the file again.
  move(wide: false) {
    $0.remember(route, for: project, tab: .files)
    $0[.projects] = [route]
  }
  write()
  move(wide: false) { $0.tab = .tasks }
  #expect(isAsWritten)

  // On an opened Duo another place of the project stands in front, and leads back to it.
  move(wide: true) { $0[.projects] = [] }
  #expect(isAsWritten)

  // Back on a phone leaves the place's memory as it is.
  move(wide: false) { $0[.projects] = [route] }
  move(wide: false) { $0[.projects] = [] }
  #expect(paths.remembered(for: project, tab: .files) == route)
  #expect(!file().asSource && file().composer.text.isEmpty)

  // Closing it on an opened Duo clears that memory.
  write()
  move(wide: true) { $0.remember(nil, for: project, tab: .files) }
  #expect(!file().asSource && file().composer.text.isEmpty)
}

@Test func aSearchAsksNoMoreThanTheComputerTakes() {
  #expect(GatewayProjectFiles.asked(" invoice \n total ") == "invoice total")
  let many = GatewayProjectFiles.asked(Array(repeating: "a", count: 40).joined(separator: " "))
  #expect(many.split(separator: " ").count == 16)
  #expect(GatewayProjectFiles.asked(String(repeating: "é", count: 300)).unicodeScalars.count == 256)
}
