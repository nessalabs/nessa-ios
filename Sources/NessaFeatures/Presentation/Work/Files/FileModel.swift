import Foundation
import Observation

/// One file of a project as it is read: its lines, the ones picked, and a find in it.
@MainActor @Observable final class FileModel {
  enum Content {
    /// `document` is a markdown file drawn as one, which its source stands behind.
    case code(document: [MarkdownBlock]?, cut: Bool)
    case empty
    case binary(size: Int)
  }

  private(set) var content: Loaded<Content> = .loading
  var code: CodeDocument?
  var choice: LineChoice
  var asSource: Bool
  private(set) var find: FileFind?
  var words = ""
  /// What is being asked about the file, kept while finding takes the place of its box.
  @ObservationIgnored let composer = ComposerDraftViewModel()

  @ObservationIgnored private var reader: ProjectFileReader?
  private let project: String
  private let path: String
  private let line: Int?

  init(port: (any ProjectFilesGateway)?, project: String, path: String, line: Int?) {
    self.project = project
    self.path = path
    self.line = line
    choice = LineChoice(line)
    asSource = line != nil
    use(port)
  }

  func use(_ port: (any ProjectFilesGateway)?) {
    reader = port.map { ProjectFileReader(port: $0, project: project) }
  }

  var document: [MarkdownBlock]? {
    guard !asSource, case .code(let document, _) = content.value else { return nil }
    return document
  }
  var hasDocument: Bool {
    if case .code(.some, _) = content.value { return true }
    return false
  }
  var cut: Bool {
    if case .code(_, let cut) = content.value { return cut }
    return false
  }

  /// The line to bring into view: the one found, or the one the file was opened at.
  var target: Int? {
    if let find { return find.line }
    return line.map { min($0, code?.lines.count ?? $0) - 1 }
  }
  /// What is lit: the line found while finding, else the lines picked.
  var lit: CodeLineChoice? {
    find.map { $0.line.map { CodeLineChoice(ids: $0...$0, side: .new) } } ?? choice.lit
  }

  func load() async {
    guard let reader else {
      content = .failed(WorkCopy.notOffered)
      return
    }
    do {
      let outcome = try await reader.read(path)
      guard !Task.isCancelled else { return }
      switch outcome {
      case .missing: showWithoutCode(.failed("This file isn’t in the project any more."))
      case .binary(let size): showWithoutCode(.ready(.binary(size: size)))
      case .text("", cut: _): showWithoutCode(.ready(.empty))
      case .text(let text, let cut):
        async let document = Self.document(text, path: path)
        let code = await CodeDocument.file(text, path: path)
        let blocks = await document
        guard !Task.isCancelled else { return }
        self.code = code
        content = .ready(.code(document: blocks, cut: cut))
        await search()
      }
    } catch {
      guard !Task.isCancelled, content.value == nil else { return }
      content = .failed(
        (error as? WorkRefusal)?.code == "file_keeps_changing"
          ? "This file is being written right now." : FileCopy.reason(error))
    }
  }

  /// Nothing of an earlier text stays to be copied or asked about.
  private func showWithoutCode(_ content: Loaded<Content>) {
    code = nil
    choice.clear()
    find = nil
    words = ""
    self.content = content
  }

  @concurrent private nonisolated static func document(_ text: String, path: String) async
    -> [MarkdownBlock]?
  {
    guard TextFileKind.detect(name: FileName(path).name, mimeType: "") == .markdown else {
      return nil
    }
    let blocks = MarkdownBlocks.parse(text)
    return blocks.isEmpty ? nil : blocks
  }

  // MARK: Finding

  var finding: Bool { find != nil }
  func toggleFind() {
    if finding {
      find = nil
      words = ""
    } else {
      asSource = true
      find = FileFind()
    }
  }

  /// Finds the words as they are now, off the main actor, going on from the line looked at.
  func search() async {
    guard let near = find?.line ?? (finding ? 0 : nil), let lines = code?.lines else { return }
    let words = words
    let found = await Self.find(words, in: lines, near: near)
    if !Task.isCancelled, finding, words == self.words { find = found }
  }
  @concurrent private nonisolated static func find(
    _ words: String, in lines: [CodeLine], near: Int
  ) async -> FileFind { FileFind(words, in: lines, near: near) }

  func move(_ step: Int) { find?.move(step) }

  // MARK: Picked lines

  func tap(_ line: CodeLine) {
    if let number = line.new { choice.tap(number) }
  }
  /// The picked lines, or the whole file.
  var copied: String {
    (code?.lines ?? []).filter { line in
      choice.lines.map { $0.contains(line.new ?? 0) } ?? true
    }.map(\.text).joined(separator: "\n")
  }
}
