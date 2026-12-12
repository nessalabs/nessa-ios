import Foundation
import Testing

@testable import NessaFeatures

private func scratchRoot() -> URL {
  FileManager.default.temporaryDirectory.appendingPathComponent(
    "FilePreviewTests-\(UUID().uuidString)", isDirectory: true)
}

private func waitFor(_ condition: @MainActor () -> Bool) async throws {
  for _ in 0..<1000 {
    if await condition() { return }
    try await Task.sleep(for: .milliseconds(2))
  }
  throw NessaGatewayError.timeout
}

/// A fetch that waits until the test lets it answer.
private actor Gate {
  private var waiter: CheckedContinuation<Result<Data, any Error>, Never>?
  private var early: Result<Data, any Error>?
  func wait() async throws -> Data {
    if let early { return try early.get() }
    return try await withCheckedContinuation { waiter = $0 }.get()
  }
  func answer(_ result: Result<Data, any Error>) {
    if let waiter { waiter.resume(returning: result) } else { early = result }
    waiter = nil
  }
  var waiting: Bool { waiter != nil }
}

@Test func previewNamesKeepTheRealNameAndAddAnExtensionOnlyWhenMissing() {
  #expect(FilePreviewFiles.fileName(name: "report.pdf", mimeType: "application/pdf") == "report.pdf")
  // The name's own extension wins over a generic type.
  #expect(
    FilePreviewFiles.fileName(name: "main.swift", mimeType: "application/octet-stream")
      == "main.swift")
  #expect(FilePreviewFiles.fileName(name: "README", mimeType: "text/plain") == "README.txt")
  #expect(FilePreviewFiles.fileName(name: "scan", mimeType: "Application/PDF") == "scan.pdf")
  // Nothing in a name leaves its folder or hides it.
  #expect(FilePreviewFiles.fileName(name: "../a/b:c.txt", mimeType: "text/plain") == "-a-b-c.txt")
  #expect(FilePreviewFiles.fileName(name: ".env", mimeType: "text/plain") == "env.txt")
  #expect(FilePreviewFiles.fileName(name: "  ", mimeType: "application/pdf") == "File.pdf")
  #expect(FilePreviewFiles.fileName(name: "", mimeType: "application/x-unknown") == "File")
}

@Test func previewCopiesAreWrittenInTheirOwnFolderAndRemovedWithIt() throws {
  let root = scratchRoot()
  defer { try? FileManager.default.removeItem(at: root) }
  let data = Data("hello".utf8)
  let first = try FilePreviewFiles.write(data, name: "notes.md", mimeType: "text/markdown", in: root)
  let second = try FilePreviewFiles.write(
    data, name: "notes.md", mimeType: "text/markdown", in: root)
  #expect(first.lastPathComponent == "notes.md")
  #expect(first != second)
  #expect(try Data(contentsOf: first) == data)
  #expect(first.deletingLastPathComponent().deletingLastPathComponent().path == root.path)
  FilePreviewFiles.remove(first, root: root)
  #expect(!FileManager.default.fileExists(atPath: first.deletingLastPathComponent().path))
  #expect(FileManager.default.fileExists(atPath: second.path))
  // A file outside the root is never removed.
  let outside = scratchRoot().appendingPathComponent("keep.txt")
  try FileManager.default.createDirectory(
    at: outside.deletingLastPathComponent(), withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: outside.deletingLastPathComponent()) }
  try data.write(to: outside)
  FilePreviewFiles.remove(outside, root: root)
  #expect(FileManager.default.fileExists(atPath: outside.path))
}

@Test func writingAPreviewClearsCopiesLeftLongAgo() throws {
  let root = scratchRoot()
  defer { try? FileManager.default.removeItem(at: root) }
  let old = try FilePreviewFiles.write(Data([1]), name: "old.bin", mimeType: "", in: root)
  try FileManager.default.setAttributes(
    [.modificationDate: Date.now.addingTimeInterval(-2 * FilePreviewFiles.staleAge)],
    ofItemAtPath: old.deletingLastPathComponent().path)
  let recent = try FilePreviewFiles.write(Data([2]), name: "recent.bin", mimeType: "", in: root)
  let fresh = try FilePreviewFiles.write(Data([3]), name: "new.bin", mimeType: "", in: root)
  #expect(!FileManager.default.fileExists(atPath: old.path))
  #expect(FileManager.default.fileExists(atPath: recent.path))
  #expect(FileManager.default.fileExists(atPath: fresh.path))
}

@Test @MainActor func aFileOpensOneAtATimeAndItsCopyGoesWhenTheViewerCloses() async throws {
  let root = scratchRoot()
  defer { try? FileManager.default.removeItem(at: root) }
  let loader = FilePreviewLoader(root: root)
  let gate = Gate()
  let size = FilePreviewLoader.progressFloor * 2
  loader.open(id: "a", name: "big.pdf", mimeType: "application/pdf", size: size) { progress in
    progress(size / 2)
    return try await gate.wait()
  }
  #expect(loader.opening == "a")
  // Another file waits for the first: the tap is ignored.
  loader.open(id: "b", name: "other.txt", mimeType: "text/plain", size: 1) { _ in Data() }
  #expect(loader.opening == "a")
  try await waitFor { loader.progress == 0.5 }
  await gate.answer(.success(Data("pdf".utf8)))
  try await waitFor { loader.preview != nil }
  let url = try #require(loader.preview)
  #expect(loader.opening == nil)
  #expect(loader.progress == nil)
  #expect(url.lastPathComponent == "big.pdf")
  #expect(try Data(contentsOf: url) == Data("pdf".utf8))
  loader.closePreview()
  #expect(loader.preview == nil)
  #expect(!FileManager.default.fileExists(atPath: url.deletingLastPathComponent().path))
}

@Test @MainActor func aSmallFileShowsOnlyASpinner() async throws {
  let loader = FilePreviewLoader(root: scratchRoot())
  let gate = Gate()
  loader.open(id: "a", name: "a.txt", mimeType: "text/plain", size: 10) { progress in
    progress(5)
    return try await gate.wait()
  }
  #expect(loader.progress == nil)
  loader.cancel()
  #expect(loader.opening == nil)
  await gate.answer(.success(Data()))
}

@Test @MainActor func aFileThatCannotBeFetchedSaysWhyAndShowsNothing() async throws {
  let root = scratchRoot()
  defer { try? FileManager.default.removeItem(at: root) }
  let loader = FilePreviewLoader(root: root)
  loader.open(id: "a", name: "gone.pdf", mimeType: "application/pdf", size: 3) { _ in
    throw HeldFileError.notHeld
  }
  try await waitFor { loader.failed }
  #expect(loader.opening == nil)
  #expect(loader.preview == nil)
  #expect(loader.failureMessage == "Your Mac no longer keeps this file.")
  loader.open(id: "b", name: "x.pdf", mimeType: "application/pdf", size: 3) { _ in
    throw NessaGatewayError.disconnected
  }
  try await waitFor { loader.failed && loader.opening == nil }
  #expect(loader.failureMessage == "It couldn’t be fetched from your Mac. Try again in a moment.")
  // Nothing was written for a file that never arrived.
  let left = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
  #expect(left.isEmpty)
}

@Test func aFileCarriesItsBytesOrIsReadFromTheGatewayOnlyWhenHeld() async throws {
  let service = MessagingService(repository: MockRepository())
  let carried = NessaFileAttachment(name: "a.txt", mimeType: "text/plain", data: Data("a".utf8))
  #expect(try await service.fileData(for: carried, conversationID: "c") == Data("a".utf8))
  let linked = NessaFileAttachment(name: "b.txt", mimeType: "text/plain")
  #expect(!FilePreviewLoader.canOpen(linked))
  await #expect(throws: HeldFileError.unavailable) {
    try await service.fileData(for: linked, conversationID: "c")
  }
  // A held upload is read only by a repository that reads held files.
  let held = NessaFileAttachment(
    held: .init(
      digest: "sha256:" + String(repeating: "a", count: 64), mimeType: "text/plain", size: 1,
      name: "c.txt"))
  #expect(FilePreviewLoader.canOpen(held))
  #expect(held.name == "c.txt")
  await #expect(throws: HeldFileError.unavailable) {
    try await service.fileData(for: held, conversationID: "c")
  }
}

@Test func uploadedFilesKeepWhatNamesTheirBytesAsArtifactsAndMessages() {
  let upload = NessaUploadedFile(
    digest: "sha256:" + String(repeating: "b", count: 64), mimeType: "application/pdf", size: 9,
    name: "plan.pdf")
  var turn = NessaTurn(executionId: "t", userText: "", status: "completed", error: nil, parts: [])
  turn.uploads = [upload]
  let artifacts = ConversationArtifact.collect(from: [turn])
  guard case .file(let file) = artifacts.first?.content else {
    Issue.record("no file artifact")
    return
  }
  #expect(file.held == upload)
  #expect(file.name == "plan.pdf")
  let messages = ConversationReplies(turns: [turn], targets: [:], agentName: "A").messages
  #expect(messages.contains { $0.content == .file(NessaFileAttachment(held: upload)) })
}
