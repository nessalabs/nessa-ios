import Foundation
import Testing

@testable import NessaFeatures

@Test func textFilesAreDetectedByExtensionThenMIMEType() {
  #expect(TextFileKind.detect(name: "Ideas.md", mimeType: "application/octet-stream") == .markdown)
  #expect(TextFileKind.detect(name: "Notes.MARKDOWN", mimeType: "") == .markdown)
  #expect(TextFileKind.detect(name: "notes.txt", mimeType: "text/plain") == .plain)
  #expect(TextFileKind.detect(name: "server.log", mimeType: "") == .plain)
  #expect(TextFileKind.detect(name: "data.json", mimeType: "") == .json)
  for name in ["main.swift", "app.py", "index.js", "types.ts", "ci.yaml", "table.csv", "page.html"] {
    #expect(TextFileKind.detect(name: name, mimeType: "") == .source, "\(name)")
  }
  #expect(TextFileKind.detect(name: "Makefile", mimeType: "") == .source)
  // No extension: the MIME type decides.
  #expect(TextFileKind.detect(name: "Ideas", mimeType: "text/markdown; charset=utf-8") == .markdown)
  #expect(TextFileKind.detect(name: "notes", mimeType: "text/plain") == .plain)
  #expect(TextFileKind.detect(name: "reply", mimeType: "application/ld+json") == .json)
  #expect(TextFileKind.detect(name: "page", mimeType: "text/html") == .source)
}

@Test func quickLookKeepsDocumentsPicturesAndRichText() {
  #expect(TextFileKind.detect(name: "Report.pdf", mimeType: "application/pdf") == nil)
  #expect(TextFileKind.detect(name: "photo.png", mimeType: "image/png") == nil)
  #expect(TextFileKind.detect(name: "Deck.pptx", mimeType: "") == nil)
  #expect(TextFileKind.detect(name: "letter.rtf", mimeType: "text/rtf") == nil)
  #expect(TextFileKind.detect(name: "icon", mimeType: "image/svg+xml") == nil)
  #expect(TextFileKind.detect(name: "blob", mimeType: "application/octet-stream") == nil)
}

@Test func validJSONIsPrettyPrintedInItsOwnOrder() {
  let json = #"{"b":1,"a":[1,2.50,{"s":"x, \"y\": {z}"}],"e":{},"f":[]}"#
  let pretty = TextFileContent.prettyJSON(json)
  #expect(
    pretty == """
      {
        "b": 1,
        "a": [
          1,
          2.50,
          {
            "s": "x, \\"y\\": {z}"
          }
        ],
        "e": {},
        "f": []
      }
      """)
  #expect(TextFileContent.prettyJSON("{nope") == nil)
}

@Test func jsonFilesShowPrettyPrintedLinesAndInvalidOnesAsWritten() {
  let content = TextFileContent.make(Data(#"{"a":1}"#.utf8), as: .json)
  #expect(content.lines == ["{", "  \"a\": 1", "}"])
  let broken = TextFileContent.make(Data("{\"a\":\n".utf8), as: .json)
  #expect(broken.lines == ["{\"a\":"])
}

@Test func linesKeepBlanksAndDropTheFinalBreak() {
  let content = TextFileContent.make(Data("one\r\n\r\nthree\n".utf8), as: .plain)
  #expect(content.lines == ["one", "", "three"])
  #expect(content.truncation == nil)
}

@Test func largeFilesAreCappedByLinesAndSaySo() {
  let lines = (1...(TextFileContent.maximumLines + 10)).map { "line \($0)" }
  let content = TextFileContent.make(Data(lines.joined(separator: "\n").utf8), as: .source)
  #expect(content.lines.count == TextFileContent.maximumLines)
  #expect(content.lines.last == "line \(TextFileContent.maximumLines)")
  #expect(content.truncation == .lines(TextFileContent.maximumLines))
  #expect(TextFileViewer.note(.lines(5_000)).hasPrefix("Showing the first 5,000 lines"))

  let exact = (1...TextFileContent.maximumLines).map { "\($0)" }.joined(separator: "\n") + "\n"
  #expect(TextFileContent.make(Data(exact.utf8), as: .plain).truncation == nil)
}

@Test func largeFilesAreCappedByBytesAtALineBreak() {
  let line = String(repeating: "a", count: 99) + "\n"
  let data = Data(String(repeating: line, count: TextFileContent.maximumBytes / 100 + 5).utf8)
  let content = TextFileContent.make(data, as: .markdown)
  #expect(content.truncation == .bytes(TextFileContent.maximumBytes))
  #expect(content.text.utf8.count <= TextFileContent.maximumBytes)
  #expect(content.text.split(separator: "\n").allSatisfy { $0.count == 99 })
}

@Test func veryLongLinesAreBrokenIntoPieces() {
  let long = String(repeating: "x", count: TextFileContent.maximumLineLength * 2 + 3)
  let content = TextFileContent.make(Data(long.utf8), as: .source)
  #expect(content.lines.map(\.count) == [
    TextFileContent.maximumLineLength, TextFileContent.maximumLineLength, 3,
  ])
}

@Test func markdownFilesParseIntoHeadingsListsAndCode() throws {
  let markdown = """
    # Ideas

    Some **bold** text.

    - first
    - second

    ```swift
    let x = 1
    ```
    """
  let url = FileManager.default.temporaryDirectory
    .appendingPathComponent(UUID().uuidString).appendingPathExtension("md")
  try Data(markdown.utf8).write(to: url)
  defer { try? FileManager.default.removeItem(at: url) }
  let loaded = TextFileViewer.load(TextFilePreview(url: url, name: "Ideas.md", kind: .markdown))
  guard case .markdown(let blocks, let truncation) = loaded else {
    Issue.record("expected markdown, got \(loaded)")
    return
  }
  #expect(truncation == nil)
  #expect(blocks.map(\.kind) == [
    .heading(level: 1), .paragraph, .listItem(ordinal: nil, depth: 1),
    .listItem(ordinal: nil, depth: 1), .code(language: "swift"),
  ])
  #expect(String(blocks[4].text.characters) == "let x = 1")
}

@Test func emptyAndMissingFilesSayWhy() throws {
  let url = FileManager.default.temporaryDirectory
    .appendingPathComponent(UUID().uuidString).appendingPathExtension("txt")
  try Data().write(to: url)
  defer { try? FileManager.default.removeItem(at: url) }
  guard case .empty = TextFileViewer.load(TextFilePreview(url: url, name: "a.txt", kind: .plain))
  else {
    Issue.record("expected empty")
    return
  }
  let missing = url.appendingPathExtension("gone")
  guard
    case .failed = TextFileViewer.load(TextFilePreview(url: missing, name: "a", kind: .plain))
  else {
    Issue.record("expected failure")
    return
  }
}

/// Waits, a bounded while, for `loader` to show its file.
@MainActor private func shown(_ loader: FilePreviewLoader) async throws {
  for _ in 0..<1000 where loader.preview == nil {
    try await Task.sleep(for: .milliseconds(2))
  }
  try #require(loader.preview != nil)
}

@MainActor @Test func loaderSendsTextFilesToTheTextViewerAndOthersToQuickLook() async throws {
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: root) }
  let loader = FilePreviewLoader(cache: FilePreviewCache(root: root))
  loader.open(id: "1", key: "md", name: "Ideas", mimeType: "text/markdown", size: 3) { sink in
    try sink(Data("# A".utf8))
  }
  try await shown(loader)
  #expect(loader.textPreview?.kind == .markdown)
  #expect(loader.quickLookPreview == nil)
  loader.closePreview()
  #expect(loader.textPreview == nil)

  loader.open(id: "2", key: "pdf", name: "Report.pdf", mimeType: "application/pdf", size: 3) {
    sink in try sink(Data("%PD".utf8))
  }
  try await shown(loader)
  #expect(loader.textPreview == nil)
  #expect(loader.quickLookPreview != nil)
  loader.closePreview()
}
