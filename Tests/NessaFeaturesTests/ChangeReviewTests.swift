import Foundation
import Testing

@testable import NessaFeatures

@MainActor private final class Kept: ChatPreferences {
  var lists: [String: [String]] = [:]
  var maps: [String: [String: String]] = [:]
  func strings(forKey key: String) -> [String]? { lists[key] }
  func mapping(forKey key: String) -> [String: String]? { maps[key] }
  func save(_ value: [String], forKey key: String) { lists[key] = value }
  func save(_ value: [String: String], forKey key: String) { maps[key] = value }
  func remove(forKey key: String) {
    lists[key] = nil
    maps[key] = nil
  }
}

/// A folder whose files the tests change.
private actor Folder: ChangesGateway {
  var version = 1
  var texts: [String: (old: String, new: String)]
  var guide: ChangeGuide?
  var refusal: WorkRefusal?
  /// How many more reads say the folder moved.
  var moving = 0
  private(set) var lists = 0
  private(set) var reads = 0

  init(_ texts: [String: (old: String, new: String)]) { self.texts = texts }

  func write(_ text: String, to path: String) {
    version += 1
    texts[path]?.new = text
  }
  func drop(_ path: String) {
    version += 1
    texts[path] = nil
  }
  func refuse(_ refusal: WorkRefusal?) { self.refusal = refusal }
  func move(_ times: Int) { moving = times }
  func set(_ guide: ChangeGuide?) { self.guide = guide }

  func changes(in chat: String) throws -> ChangeList {
    lists += 1
    if let refusal { throw refusal }
    let files = texts.keys.sorted().map {
      ChangedFile(
        path: $0, status: .modified, additions: 1, deletions: 1, oldBlob: texts[$0]?.old,
        newBlob: texts[$0]?.new)
    }
    return ChangeList(
      state: .ready, version: "\(version)", root: "/r", files: files, count: files.count)
  }
  func guide(in chat: String) -> ChangeGuide? { guide }
  func contents(of file: ChangedFile, in chat: String, version: String) throws
    -> (old: ChangedFileText, new: ChangedFileText)
  {
    reads += 1
    if let refusal { throw refusal }
    if moving > 0 {
      moving -= 1
      return (.moved, .moved)
    }
    guard version == "\(self.version)", let text = texts[file.path] else { return (.moved, .moved) }
    return (.text(text.old), .text(text.new))
  }
}

@MainActor private func review(_ folder: Folder, _ kept: Kept = Kept()) -> ChangeReview {
  ChangeReviews(preferences: kept).review(of: "chat", on: "mac", port: folder)
}

@MainActor private func write(_ text: String, on line: Int, of path: String, in review: ChangeReview)
  throws -> UUID
{
  let line = try #require(review.code(of: path)?.lines[line])
  let id = try #require(review.startNote(on: line, in: path))
  review.write(text, in: id)
  return id
}

@Test @MainActor func aFileThatMovedIsReadFromTheNewList() async {
  let folder = Folder(["a": ("1", "2")])
  let review = review(folder)
  await review.refresh()
  await folder.write("3", to: "a")
  await review.load("a")
  #expect(review.code(of: "a")?.lines.map(\.text) == ["1", "3"])
  #expect(review.list?.version == "2")
}

@Test @MainActor func aFileThatKeepsMovingSaysSo() async {
  let folder = Folder(["a": ("1", "2")])
  let review = review(folder)
  await folder.move(99)
  await review.load("a")
  guard case .nothing = review.state(of: "a") else {
    Issue.record("still \(review.state(of: "a"))")
    return
  }
  #expect(await folder.reads == 3)
  await folder.move(0)
  await review.readAgain("a")
  #expect(review.code(of: "a") != nil)
}

@Test @MainActor func theOldLinesStayWhileNewOnesCannotBeRead() async {
  let folder = Folder(["a": ("1", "2")])
  let review = review(folder)
  await review.load("a")
  await folder.write("3", to: "a")
  await review.refresh()
  await folder.refuse(WorkRefusal(code: "unavailable"))
  await review.load("a")
  #expect(review.code(of: "a")?.lines.last?.text == "2")
  await review.refresh()
  #expect(review.list?.version == "2")
  #expect(review.failure != nil)
}

@Test @MainActor func aFileIsReadOnceWhileItStaysTheSame() async {
  let folder = Folder(["a": ("1", "2")])
  let review = review(folder)
  await review.load("a")
  await review.refresh()
  await review.load("a")
  #expect(await folder.reads == 1)
  await review.refreshIfOld()
  #expect(await folder.lists == 2)
}

@Test @MainActor func aNoteSurvivesTheAppAndFollowsItsLines() async throws {
  let folder = Folder(["a": ("x\ny", "x\nY")])
  let kept = Kept()
  let first = review(folder, kept)
  await first.load("a")
  _ = try write("Why?", on: 2, of: "a", in: first)

  await folder.write("top\nx\nY", to: "a")
  let second = review(folder, kept)
  #expect(second.writtenCount == 1)
  await second.load("a")
  let note = try #require(second.notes.first)
  #expect(note.lines == "line 3")
  let place = try #require(second.places[note.id])
  #expect(second.code(of: "a")?.whole.filter(place.contains).map(\.text) == ["Y"])

  second.sent(second.draft)
  #expect(review(folder, kept).notes.isEmpty)
}

@Test @MainActor func aNoteWhoseLinesOrFileAreGoneIsStillSent() async throws {
  let folder = Folder(["a": ("1", "2"), "b": ("1", "2")])
  let review = review(folder)
  await review.load("a")
  await review.load("b")
  _ = try write("One", on: 1, of: "a", in: review)
  _ = try write("Two", on: 1, of: "b", in: review)
  await folder.write("9", to: "a")
  await folder.drop("b")
  await review.refresh()
  await review.load("a")
  #expect(review.places[review.notes[0].id] == nil)
  #expect(review.writtenCount == 2)
}

@Test @MainActor func aNoteGrowsToAnotherLineAndAnEmptyOneIsDropped() async throws {
  let folder = Folder(["a": ("", "1\n2\n3")])
  let review = review(folder)
  await review.load("a")
  let id = try write("Both", on: 2, of: "a", in: review)
  review.move(id, from: 2, to: 1)
  #expect(review.notes[0].lines == "lines 2 to 3")
  let line = try #require(review.code(of: "a")?.lines[0])
  _ = review.startNote(on: line, in: "a")
  #expect(review.notes.count == 2 && review.writtenCount == 1)
  review.tidyNotes()
  #expect(review.notes.map(\.id) == [id])
}

@Test @MainActor func aReviewedMarkGoesOnceTheFileChanges() async throws {
  let folder = Folder(["a": ("1", "2"), "b": ("1", "2")])
  let kept = Kept()
  let review = review(folder, kept)
  await review.refresh()
  review.mark([try #require(review.file("a"))], reviewed: true)
  #expect(review.reviewedCount == 1)
  await folder.write("3", to: "a")
  await review.refresh()
  #expect(review.reviewedCount == 0)
}

@Test @MainActor func aGuideForAnotherRepositoryIsLeftOutAndAnOlderOneSaysSo() async {
  let folder = Folder(["a": ("1", "2")])
  func guide(_ root: String) -> ChangeGuide {
    ChangeGuide(
      title: "T", summary: "", points: [], parts: [.init(id: 0, title: "", text: "", files: [])],
      version: "1", root: root)
  }
  let review = review(folder)
  await folder.set(guide("/other"))
  await review.refresh()
  #expect(review.guide == nil)
  await folder.set(guide("/r"))
  await review.refresh()
  #expect(review.guide != nil && !review.guideIsOlder)
  await folder.write("3", to: "a")
  await review.refresh()
  #expect(review.guideIsOlder)
}

@Test @MainActor func whatIsWrittenWhileNotesAreSentStays() async throws {
  let folder = Folder(["a": ("", "1\n2\n3")])
  let kept = Kept()
  let first = review(folder, kept)
  await first.load("a")
  let same = try write("Same", on: 0, of: "a", in: first)
  let edited = try write("Before", on: 1, of: "a", in: first)
  first.words = "Please fix"
  let draft = first.draft

  first.write("After", in: edited)
  let added = try write("New", on: 2, of: "a", in: first)
  first.words = "Please fix both"
  await folder.write("0\n1\n2\n3", to: "a")
  await first.refresh()
  await first.load("a")
  first.sent(draft)

  #expect(!draft.text.contains("After") && draft.text.contains("Before"))
  #expect(first.notes.map(\.id) == [edited, added] && first.places[same] == nil)
  #expect(first.notes.map(\.text) == ["After", "New"] && first.words == "Please fix both")
  #expect(review(folder, kept).notes.map(\.text) == ["After", "New"])
  first.sent(first.draft)
  #expect(first.notes.isEmpty && first.draft.isEmpty)
}
