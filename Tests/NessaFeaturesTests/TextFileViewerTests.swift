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

@Test func dotfilesAreKnownByTheirWholeName() {
  for name in [".gitignore", ".env", ".editorconfig", ".dockerignore", ".env.local", ".ZSHRC"] {
    #expect(
      TextFileKind.detect(name: name, mimeType: "application/octet-stream") == .source, "\(name)")
  }
  #expect(TextFileKind.detect(name: ".DS_Store", mimeType: "application/octet-stream") == nil)
}

@Test func quickLookKeepsDocumentsPicturesAndRichText() {
  #expect(TextFileKind.detect(name: "Report.pdf", mimeType: "application/pdf") == nil)
  #expect(TextFileKind.detect(name: "photo.png", mimeType: "image/png") == nil)
  #expect(TextFileKind.detect(name: "Deck.pptx", mimeType: "") == nil)
  #expect(TextFileKind.detect(name: "letter.rtf", mimeType: "text/rtf") == nil)
  #expect(TextFileKind.detect(name: "icon", mimeType: "image/svg+xml") == nil)
  #expect(TextFileKind.detect(name: "blob", mimeType: "application/octet-stream") == nil)
}

@Test func validJSONIsPrettyPrintedInItsOwnOrder() throws {
  let json = #"{"b":1,"a":[1,2.50,{"s":"x, \"y\": {z}"}],"e":{},"f":[]}"#
  let pretty = try #require(try TextFileContent.prettyJSON(json))
  #expect(!pretty.truncated)
  #expect(
    pretty.text == """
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
  #expect(try TextFileContent.prettyJSON("{nope") == nil)
}

@Test func deepOrHugeJSONStopsAtTheBoundsAndSaysSo() throws {
  // Deep nesting: each level adds indentation to every line beneath it.
  let depth = 400
  let deep =
    String(repeating: "[", count: depth)
    + Array(repeating: "1", count: 20_000).joined(separator: ",")
    + String(repeating: "]", count: depth)
  if let pretty = try TextFileContent.prettyJSON(deep) {
    #expect(pretty.truncated)
    #expect(pretty.text.utf8.count <= TextFileContent.maximumPrettyBytes)
    #expect(pretty.text.split(separator: "\n").count <= TextFileContent.maximumLines)
  }
  let content = try TextFileContent.make(Data(deep.utf8), as: .json)
  #expect(content.text.utf8.count <= TextFileContent.maximumPrettyBytes)
  #expect(content.lines.count <= TextFileContent.maximumLines)

  // Many elements, shallow: capped by lines.
  let wide = "[" + Array(repeating: "{\"k\":[1,2]}", count: 50_000).joined(separator: ",") + "]"
  let shown = try TextFileContent.make(Data(wide.utf8), as: .json)
  #expect(shown.lines.count <= TextFileContent.maximumLines)
  #expect(shown.truncation == .lines(TextFileContent.maximumLines))
  #expect(shown.lines.first == "[")
}

@Test func jsonFilesShowPrettyPrintedLinesAndInvalidOnesAsWritten() throws {
  let content = try TextFileContent.make(Data(#"{"a":1}"#.utf8), as: .json)
  #expect(content.lines == ["{", "  \"a\": 1", "}"])
  let broken = try TextFileContent.make(Data("{\"a\":\n".utf8), as: .json)
  #expect(broken.lines == ["{\"a\":"])
}

@Test func linesKeepBlanksAndDropTheFinalBreak() throws {
  let content = try TextFileContent.make(Data("one\r\n\r\nthree\n".utf8), as: .plain)
  #expect(content.lines == ["one", "", "three"])
  #expect(content.truncation == nil)
}

@Test func largeFilesAreCappedByLinesAndSaySo() throws {
  let lines = (1...(TextFileContent.maximumLines + 10)).map { "line \($0)" }
  let content = try TextFileContent.make(Data(lines.joined(separator: "\n").utf8), as: .source)
  #expect(content.lines.count == TextFileContent.maximumLines)
  #expect(content.lines.last == "line \(TextFileContent.maximumLines)")
  #expect(content.truncation == .lines(TextFileContent.maximumLines))
  #expect(TextFileViewer.note(.lines(5_000)).hasPrefix("Showing the first 5,000 lines"))

  let exact = (1...TextFileContent.maximumLines).map { "\($0)" }.joined(separator: "\n") + "\n"
  #expect(try TextFileContent.make(Data(exact.utf8), as: .plain).truncation == nil)
}

@Test func aFileOfNothingButBreaksStopsAtTheCap() throws {
  let breaks = Data(repeating: UInt8(ascii: "\n"), count: TextFileContent.maximumBytes)
  let content = try TextFileContent.make(breaks, as: .plain)
  #expect(content.lines.count == TextFileContent.maximumLines)
  let allEmpty = content.lines.allSatisfy { $0.isEmpty }
  #expect(allEmpty)
  #expect(content.truncation == .lines(TextFileContent.maximumLines))
}

@Test func markdownIsCappedByLinesBeforeItIsParsed() throws {
  let lines = (1...(TextFileContent.maximumLines + 50)).map { "- item \($0)" }
  let content = try TextFileContent.make(Data(lines.joined(separator: "\n").utf8), as: .markdown)
  #expect(content.truncation == .lines(TextFileContent.maximumLines))
  #expect(content.text.split(separator: "\n").count == TextFileContent.maximumLines)
  #expect(content.text.hasSuffix("- item \(TextFileContent.maximumLines)"))
  let exact = lines.prefix(TextFileContent.maximumLines).joined(separator: "\n") + "\n"
  #expect(try TextFileContent.make(Data(exact.utf8), as: .markdown).truncation == nil)
}

@Test func largeFilesAreCappedByBytesAtALineBreak() throws {
  let line = String(repeating: "a", count: 999) + "\n"
  let data = Data(String(repeating: line, count: TextFileContent.maximumBytes / 1000 + 5).utf8)
  let content = try TextFileContent.make(data, as: .markdown)
  #expect(content.truncation == .bytes(TextFileContent.maximumBytes))
  #expect(content.text.utf8.count <= TextFileContent.maximumBytes)
  #expect(content.text.split(separator: "\n").allSatisfy { $0.count == 999 })
}

@Test func veryLongLinesAreBrokenIntoPieces() throws {
  let long = String(repeating: "x", count: TextFileContent.maximumLineLength * 2 + 3)
  let content = try TextFileContent.make(Data(long.utf8), as: .source)
  #expect(content.lines.map(\.count) == [
    TextFileContent.maximumLineLength, TextFileContent.maximumLineLength, 3,
  ])
}

@Test func textIsReadInUTF16AndLegacyEncodingsTooButNotBinary() throws {
  var utf16 = Data([0xFF, 0xFE])
  utf16.append("héllo\nwörld".data(using: .utf16LittleEndian)!)
  #expect(try TextFileContent.make(utf16, as: .plain).lines == ["héllo", "wörld"])

  var utf8Marked = Data([0xEF, 0xBB, 0xBF])
  utf8Marked.append(Data("hi".utf8))
  #expect(try TextFileContent.make(utf8Marked, as: .plain).lines == ["hi"])

  // Windows-1252: "café “quoted”".
  let legacy = Data([0x63, 0x61, 0x66, 0xE9, 0x20, 0x93, 0x71, 0x94])
  #expect(try TextFileContent.make(legacy, as: .plain).lines == ["café “q”"])

  var binary = Data("PK".utf8)
  binary.append(Data(repeating: 0, count: 64))
  binary.append(Data("text".utf8))
  #expect(TextFileContent.looksBinary(binary))
  #expect(throws: TextFileError.binary) { try TextFileContent.make(binary, as: .plain) }
  #expect(!TextFileContent.looksBinary(Data("plain text".utf8)))
}

@Test func markdownFilesParseIntoHeadingsListsAndCode() async throws {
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
  let loaded = await TextFileViewer.load(
    TextFilePreview(url: url, name: "Ideas.md", kind: .markdown))
  guard case .markdown(let blocks, let truncation) = loaded else {
    Issue.record("expected markdown, got \(String(describing: loaded))")
    return
  }
  #expect(truncation == nil)
  #expect(blocks.map(\.kind) == [
    .heading(level: 1), .paragraph, .listItem(ordinal: nil, depth: 1),
    .listItem(ordinal: nil, depth: 1), .code(language: "swift"),
  ])
  #expect(String(blocks[4].text.characters) == "let x = 1")
}

@Test func emptyAndMissingFilesSayWhyAndACancelledReadShowsNothing() async throws {
  let url = FileManager.default.temporaryDirectory
    .appendingPathComponent(UUID().uuidString).appendingPathExtension("txt")
  try Data("text".utf8).write(to: url)
  defer { try? FileManager.default.removeItem(at: url) }
  let file = TextFilePreview(url: url, name: "a.txt", kind: .plain)
  let cancelled = Task {
    withUnsafeCurrentTask { $0?.cancel() }
    return await TextFileViewer.load(file)
  }
  #expect(await cancelled.value == nil)

  try Data().write(to: url)
  guard case .empty = await TextFileViewer.load(file) else {
    Issue.record("expected empty")
    return
  }
  let missing = url.appendingPathExtension("gone")
  guard
    case .failed = await TextFileViewer.load(
      TextFilePreview(url: missing, name: "a", kind: .plain))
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

  // A text name over binary bytes goes to Quick Look.
  loader.open(id: "3", key: "bin", name: "dump.txt", mimeType: "text/plain", size: 64) { sink in
    try sink(Data(repeating: 0, count: 64))
  }
  try await shown(loader)
  #expect(loader.textPreview == nil)
  #expect(loader.quickLookPreview != nil)
  loader.closePreview()
}
