import Foundation
import Observation

/// One chat's changes as a person reviews them: the list, the guide, each file's lines, what is
/// marked as reviewed and the notes not sent yet. The list, a file and the notes are screens of
/// their own over this one review, so what is done on one shows on the others.
@Observable
@MainActor final class ChangeReview {
  /// What a file's screen shows.
  enum FileState {
    case loading
    case code
    /// Nothing to read, and why.
    case nothing(String)
    case failed(any Error)
  }
  /// What one sending takes along.
  struct Draft {
    let notes: [ChangeNote]
    let words: String
    var text: String { ChangeNotesMessage.text(notes, words: words) }
    var isEmpty: Bool { text.isEmpty }
  }
  private struct Read {
    var state: FileState
    var code: CodeDocument?
    /// The diff `code` is of.
    var sides: String?
  }

  private(set) var list: ChangeList?
  private(set) var order = ReviewOrder([])
  private(set) var failure: (any Error)?
  private(set) var guide: ChangeGuide?
  private(set) var notes: [ChangeNote] = []
  /// Where each note stands in its file's lines; a note missing here lost its lines.
  private(set) var places: [UUID: CodeLineChoice] = [:]
  /// Notes with something in them.
  private(set) var writtenCount = 0
  /// What the person adds to the notes before sending them.
  var words = ""
  /// A sending is under way, also when its screen was left meanwhile.
  var sending = false
  var showsGuide = false
  var guidePage = 0
  /// A file chosen in the guide's words, for the code beside them to come to.
  var guideSpot: ChangeGuide.File?
  private var reads: [String: Read] = [:]

  let chat: String
  let gateway: String
  @ObservationIgnored var port: (any ChangesGateway)?
  @ObservationIgnored private let marks: ReviewMarksShelf
  @ObservationIgnored private let shelf: ChangeNotesShelf
  @ObservationIgnored private var asked = 0
  @ObservationIgnored private var readAt: ContinuousClock.Instant?
  @ObservationIgnored private var recent: [String] = []
  /// Reading again this often in a row, a folder is being written to faster than it is read.
  private static let tries = 3
  private static let keptFiles = 16

  init(
    chat: String, gateway: String, port: (any ChangesGateway)?, marks: ReviewMarksShelf,
    shelf: ChangeNotesShelf
  ) {
    self.chat = chat
    self.gateway = gateway
    self.port = port
    self.marks = marks
    self.shelf = shelf
    notes = shelf.notes(gateway: gateway, chat: chat)
    writtenCount = notes.count { !$0.isEmpty }
  }

  // MARK: The list

  /// Reads the list unless that just happened: going from file to file must not have the computer
  /// compare its whole folder each time.
  func refreshIfOld(after age: Duration = .seconds(20)) async {
    if let readAt, readAt.duration(to: .now) < age { return }
    await refresh()
  }

  /// Reads the list and the guide again. What is shown stays until the new answer is here, and
  /// only the newest question's answer counts.
  func refresh() async {
    guard let port else {
      if list == nil { failure = WorkRefusal.notOffered }
      return
    }
    asked += 1
    let mine = asked
    do {
      async let guide = guideAnswer(port)
      var answer = try await port.changes(in: chat)
      for _ in 1..<Self.tries where answer.state == .moved { answer = try await port.changes(in: chat) }
      let read = await guide
      guard mine == asked, !Task.isCancelled else { return }
      take(answer, guide: read)
    } catch {
      guard mine == asked, !Task.isCancelled else { return }
      failure = error
    }
  }

  /// The guide helps reading and nothing waits for it, so where it can't be read the one shown
  /// stays.
  private func guideAnswer(_ port: any ChangesGateway) async -> ChangeGuide? {
    do { return try await port.guide(in: chat) } catch { return guide }
  }

  private func take(_ answer: ChangeList, guide: ChangeGuide?) {
    failure = nil
    readAt = .now
    if answer != list {
      list = answer
      order = ReviewOrder(answer.files)
      let paths = Set(answer.files.map(\.path))
      reads = reads.filter { paths.contains($0.key) }
    }
    let guide = guide.flatMap { $0.root == answer.root && !$0.parts.isEmpty ? $0 : nil }
    if self.guide != guide {
      if self.guide?.version != guide?.version { guidePage = 0 }
      self.guide = guide
    }
    if guide == nil { showsGuide = false }
  }

  /// The guide was written before the latest changes.
  var guideIsOlder: Bool { guide.map { $0.version != list?.version } ?? false }

  func file(_ path: String) -> ChangedFile? { order.index(of: path).map { order.files[$0] } }

  // MARK: Reviewed

  func reviewed(_ file: ChangedFile) -> Bool {
    marks.marks.has(file, root: list?.root, gateway: gateway)
  }
  func mark(_ files: [ChangedFile], reviewed: Bool) {
    marks.set(reviewed, files, root: list?.root, gateway: gateway)
  }
  var reviewedCount: Int { order.files.count(where: reviewed) }

  // MARK: One file

  func state(of path: String) -> FileState { reads[path]?.state ?? .loading }
  func code(of path: String) -> CodeDocument? { reads[path]?.code }
  func setCode(_ code: CodeDocument, of path: String) { reads[path]?.code = code }

  /// Reads a file's lines unless they are here already. While a newer version is read, the older
  /// one stays on screen.
  func load(_ path: String) async {
    if list == nil { await refresh() }
    for _ in 0..<Self.tries {
      guard !Task.isCancelled else { return }
      guard let port, let list, let version = list.version, let file = file(path) else { return }
      touch(path)
      if let read = reads[path], read.sides == file.sides { return }
      if reads[path]?.code == nil { reads[path] = Read(state: .loading) }
      do {
        let contents = try await port.contents(of: file, in: chat, version: version)
        guard !Task.isCancelled else { return }
        if contents.old == .moved || contents.new == .moved {
          await refresh()
          continue
        }
        guard case .text(let old) = contents.old, case .text(let new) = contents.new else {
          reads[path] = Read(
            state: .nothing(Self.reason(file, contents.old, contents.new)), sides: file.sides)
          return
        }
        let code = await CodeDocument.change(old: old, new: new, path: path)
        guard !Task.isCancelled, self.file(path)?.sides == file.sides else { continue }
        show(code, of: file)
        return
      } catch {
        guard !Task.isCancelled else { return }
        if reads[path]?.code == nil { reads[path] = Read(state: .failed(error)) }
        return
      }
    }
    if reads[path]?.code == nil {
      reads[path] = Read(state: .nothing("This file is changing right now. Try again in a moment."))
    }
  }

  /// Reads a file somebody will open next, saying nothing if it can't be read.
  func prepare(_ path: String) async {
    guard reads[path]?.sides != file(path)?.sides else { return }
    await load(path)
  }

  func readAgain(_ path: String) async {
    reads[path] = nil
    await refresh()
    await load(path)
  }

  private func show(_ code: CodeDocument, of file: ChangedFile) {
    var code = code
    for index in notes.indices where notes[index].path == file.path {
      let id = notes[index].id
      places[id] = notes[index].place(in: code.whole)
      guard let place = places[id] else { continue }
      notes[index].move(to: place, of: code.whole)
      code.reveal(place.ids.upperBound)
    }
    guard !code.whole.isEmpty, file.additions + file.deletions > 0 || code.whole.contains(where: { $0.kind != .same })
    else {
      reads[file.path] = Read(state: .nothing(Self.unchanged(file)), sides: file.sides)
      return
    }
    reads[file.path] = Read(state: .code, code: code, sides: file.sides)
  }

  /// Keeps the files read last; a long review doesn't hold every file it passed.
  private func touch(_ path: String) {
    recent.removeAll { $0 == path }
    recent.append(path)
    guard recent.count > Self.keptFiles else { return }
    reads[recent.removeFirst()] = nil
  }

  private static func reason(_ file: ChangedFile, _ old: ChangedFileText, _ new: ChangedFileText)
    -> String
  {
    if file.status == .submodule { return "This is another repository inside this one." }
    if old == .tooLarge || new == .tooLarge { return "This file is too large to show here." }
    if old == .missing || new == .missing { return "The earlier version is no longer on the computer." }
    return "This file isn’t text."
  }

  private static func unchanged(_ file: ChangedFile) -> String {
    switch file.status {
    case .added, .deleted: "This file is empty."
    case .renamed: "Moved without other changes."
    case .modified, .submodule: "Only the file’s settings changed, not its text."
    }
  }

  // MARK: Notes

  func notes(in path: String) -> [ChangeNote] { notes.filter { $0.path == path } }

  /// The note standing on `line` of `path`, if there is one.
  func note(on line: CodeLine, in path: String) -> UUID? {
    notes.first { $0.path == path && places[$0.id]?.contains(line) == true }?.id
  }

  /// Starts a note on one line; `nil` where there is nothing to note.
  func startNote(on line: CodeLine, in path: String) -> UUID? {
    guard let whole = code(of: path)?.whole,
      let choice = CodeLineChoice(from: line.id, to: line.id, in: whole),
      let note = ChangeNote(on: choice, of: whole, path: path)
    else { return nil }
    places[note.id] = choice
    notes.append(note)
    return note.id
  }

  /// Takes a note to the lines from `first` to `last`.
  func move(_ id: UUID, from first: Int, to last: Int) {
    guard let index = notes.firstIndex(where: { $0.id == id }),
      let whole = code(of: notes[index].path)?.whole,
      let choice = CodeLineChoice(from: first, to: last, in: whole)
    else { return }
    notes[index].move(to: choice, of: whole)
    places[id] = choice
    keep()
  }

  func write(_ text: String, in id: UUID) {
    guard let index = notes.firstIndex(where: { $0.id == id }), notes[index].text != text else {
      return
    }
    notes[index].text = text
    keep()
  }

  func remove(_ id: UUID) {
    notes.removeAll { $0.id == id }
    places[id] = nil
    keep()
  }

  /// Drops notes nobody wrote anything in.
  func tidyNotes(except kept: UUID? = nil) {
    for note in notes where note.isEmpty && note.id != kept { remove(note.id) }
  }

  /// The notes and words as they stand, to send while the person may go on writing.
  var draft: Draft { Draft(notes: notes.filter { !$0.isEmpty }, words: words) }

  /// `draft` went out. What was written or changed since is still to send.
  func sent(_ draft: Draft) {
    let gone = notes.filter { note in draft.notes.contains { $0.saysTheSame(as: note) } }.map(\.id)
    notes.removeAll { gone.contains($0.id) }
    for id in gone { places[id] = nil }
    if words == draft.words { words = "" }
    keep()
  }

  private func keep() {
    let written = notes.filter { !$0.isEmpty }
    if writtenCount != written.count { writtenCount = written.count }
    shelf.keep(written, gateway: gateway, chat: chat)
  }
}
