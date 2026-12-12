import Foundation
import Synchronization
import Testing

@testable import NessaFeatures

private func scratchRoot() -> URL {
  FileManager.default.temporaryDirectory.appendingPathComponent(
    "FilePreviewTests-\(UUID().uuidString)", isDirectory: true)
}

private func waitFor(_ condition: @MainActor () async -> Bool) async throws {
  for _ in 0..<1000 {
    if await condition() { return }
    try await Task.sleep(for: .milliseconds(2))
  }
  throw NessaGatewayError.timeout
}

/// A test clock that moves only when told.
private final class TestClock: Sendable {
  private let now = Mutex(Date(timeIntervalSince1970: 1_800_000_000))
  func read() -> Date { now.withLock { $0 } }
  func tick() { now.withLock { $0 = $0.addingTimeInterval(1) } }
}

/// A fetch that waits until the test lets it answer.
private actor Gate {
  private var waiter: CheckedContinuation<Result<Void, any Error>, Never>?
  private var early: Result<Void, any Error>?
  func wait() async throws {
    if let early { return try early.get() }
    try await withCheckedContinuation { waiter = $0 }.get()
  }
  func answer(_ result: Result<Void, any Error> = .success(())) {
    if let waiter { waiter.resume(returning: result) } else { early = result }
    waiter = nil
  }
  var waiting: Bool { waiter != nil }
}

private func bytes(_ count: Int, _ value: UInt8 = 7) -> Data { Data(repeating: value, count: count) }

private func folderContents(_ url: URL) -> [String] {
  ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []).sorted()
}

// MARK: Names

@Test func previewNamesKeepTheRealNameAndAddAnExtensionOnlyWhenMissing() {
  #expect(FilePreviewCache.fileName(name: "report.pdf", mimeType: "application/pdf") == "report.pdf")
  // The name's own extension wins over a generic type.
  #expect(
    FilePreviewCache.fileName(name: "main.swift", mimeType: "application/octet-stream")
      == "main.swift")
  #expect(FilePreviewCache.fileName(name: "README", mimeType: "text/plain") == "README.txt")
  #expect(FilePreviewCache.fileName(name: "scan", mimeType: "Application/PDF") == "scan.pdf")
  // Nothing in a name leaves its folder or hides it.
  #expect(FilePreviewCache.fileName(name: "../a/b:c.txt", mimeType: "text/plain") == "-a-b-c.txt")
  #expect(FilePreviewCache.fileName(name: ".env", mimeType: "text/plain") == "env.txt")
  #expect(FilePreviewCache.fileName(name: "  ", mimeType: "application/pdf") == "File.pdf")
  #expect(FilePreviewCache.fileName(name: "", mimeType: "application/x-unknown") == "File")
}

@Test func longPreviewNamesAreCutToFitKeepingTheirExtension() {
  let long = FilePreviewCache.fileName(
    name: String(repeating: "é", count: 300) + ".pdf", mimeType: "application/pdf")
  #expect(long.utf8.count <= FilePreviewCache.maximumNameBytes)
  #expect(long.hasSuffix(".pdf"))
  #expect(long.hasPrefix("éé"))
  // An "extension" too long to be one is cut with the rest.
  let odd = FilePreviewCache.fitted("a." + String(repeating: "x", count: 300))
  #expect(odd.utf8.count <= FilePreviewCache.maximumNameBytes)
  #expect(odd.hasPrefix("a.xx"))
  #expect(FilePreviewCache.fitted("short.txt") == "short.txt")
}

// MARK: Cache

@Test func aFileIsStreamedToDiskARangeAtATimeAndKeptUnderItsName() async throws {
  let root = scratchRoot()
  defer { try? FileManager.default.removeItem(at: root) }
  let cache = FilePreviewCache(root: root)
  let folder = root.appendingPathComponent("k1")
  let lease = try await cache.download("k1", name: "notes.md", mimeType: "text/markdown", size: 6)
  { sink in
    try sink(Data("abc".utf8))
    // The first range is on disk, in a partial file, before the second arrives.
    let parts = folderContents(folder).filter { $0.hasSuffix(".part") }
    #expect(parts.count == 1)
    let part = folder.appendingPathComponent(parts[0])
    #expect(try Data(contentsOf: part) == Data("abc".utf8))
    try sink(Data("def".utf8))
    #expect(try Data(contentsOf: part) == Data("abcdef".utf8))
  }
  #expect(lease.url.lastPathComponent == "notes.md")
  #expect(!lease.temporary)
  #expect(try Data(contentsOf: lease.url) == Data("abcdef".utf8))
  #expect(folderContents(folder) == ["notes.md"])
  #expect(await cache.totalBytes == 6)
}

@Test func aKeptFileReopensWithoutFetchingAgain() async throws {
  let root = scratchRoot()
  defer { try? FileManager.default.removeItem(at: root) }
  let cache = FilePreviewCache(root: root)
  let lease = try await cache.download("k", name: "a.txt", mimeType: "text/plain", size: 1) {
    try $0(Data("a".utf8))
  }
  await cache.release(lease)
  #expect(await cache.open("k")?.url == lease.url)
  #expect(await cache.open("missing") == nil)
  // A new cache over the same folder finds it on disk.
  let again = FilePreviewCache(root: root)
  #expect(await again.open("k")?.url.lastPathComponent == "a.txt")

  // Through the loader: a kept file shows with no fetch at all.
  let loader = await FilePreviewLoader(cache: cache)
  let fetches = Mutex(0)
  await loader.open(id: "row", key: "k", name: "a.txt", mimeType: "text/plain", size: 1) { _ in
    fetches.withLock { $0 += 1 }
  }
  try await waitFor { loader.preview != nil }
  #expect(fetches.withLock { $0 } == 0)
  #expect(await loader.preview == lease.url)
}

@Test func theFilesOpenedLongestAgoAreEvictedToMakeRoom() async throws {
  let root = scratchRoot()
  defer { try? FileManager.default.removeItem(at: root) }
  let clock = TestClock()
  let cache = FilePreviewCache(root: root, maximumBytes: 30, clock: { clock.read() })
  for key in ["a", "b", "c"] {
    let lease = try await cache.download(key, name: "\(key).bin", mimeType: "", size: 10) {
      try $0(bytes(10))
    }
    await cache.release(lease)
    clock.tick()
  }
  #expect(await cache.keysByAge == ["a", "b", "c"])
  // Opening "a" makes it the newest; "b" is now the oldest.
  if let lease = await cache.open("a") { await cache.release(lease) }
  clock.tick()
  #expect(await cache.keysByAge == ["b", "c", "a"])
  let d = try await cache.download("d", name: "d.bin", mimeType: "", size: 15) {
    try $0(bytes(15))
  }
  await cache.release(d)
  // 15 more needs 15 freed: "b" then "c" go, oldest first, and the total stays in the cap.
  #expect(await cache.keysByAge == ["a", "d"])
  #expect(await cache.totalBytes == 25)
  #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("b").path))
  #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("c").path))
}

@Test func aFileOpenOrDownloadingIsNeverEvicted() async throws {
  let root = scratchRoot()
  defer { try? FileManager.default.removeItem(at: root) }
  let clock = TestClock()
  let cache = FilePreviewCache(root: root, maximumBytes: 20, clock: { clock.read() })
  let open = try await cache.download("open", name: "o.bin", mimeType: "", size: 10) {
    try $0(bytes(10))
  }
  clock.tick()
  let idle = try await cache.download("idle", name: "i.bin", mimeType: "", size: 10) {
    try $0(bytes(10))
  }
  await cache.release(idle)
  clock.tick()
  // "open" is the oldest but is shown: "idle" goes instead.
  let next = try await cache.download("next", name: "n.bin", mimeType: "", size: 10) {
    try $0(bytes(10))
  }
  #expect(await cache.keysByAge == ["open", "next"])
  #expect(FileManager.default.fileExists(atPath: open.url.path))
  #expect(await cache.isPinned("open"))
  // With both pinned, a new file may go over rather than evict either.
  let over = try await cache.download("over", name: "v.bin", mimeType: "", size: 10) {
    try $0(bytes(10))
  }
  #expect(Set(await cache.keysByAge) == ["open", "next", "over"])
  await cache.release(open)
  await cache.release(next)
  await cache.release(over)
  #expect(!(await cache.isPinned("open")))
}

@Test func aFileBiggerThanTheCacheIsKeptOnlyWhileShown() async throws {
  let root = scratchRoot()
  defer { try? FileManager.default.removeItem(at: root) }
  let cache = FilePreviewCache(root: root, maximumBytes: 10)
  let lease = try await cache.download("big", name: "big.bin", mimeType: "", size: 11) {
    try $0(bytes(11))
  }
  #expect(lease.temporary)
  #expect(try Data(contentsOf: lease.url).count == 11)
  #expect(await cache.totalBytes == 0)
  #expect(await cache.open("big") == nil)
  await cache.release(lease)
  #expect(!FileManager.default.fileExists(atPath: lease.url.deletingLastPathComponent().path))
}

@Test func aFailedOrCancelledDownloadLeavesNoPartialFile() async throws {
  let root = scratchRoot()
  defer { try? FileManager.default.removeItem(at: root) }
  let cache = FilePreviewCache(root: root)
  await #expect(throws: HeldFileError.integrity) {
    try await cache.download("bad", name: "bad.pdf", mimeType: "application/pdf", size: 4) {
      try $0(bytes(4))
      throw HeldFileError.integrity
    }
  }
  #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("bad").path))
  #expect(await cache.totalBytes == 0)
  #expect(!(await cache.isPinned("bad")))

  let gate = Gate()
  let task = Task {
    try await cache.download("slow", name: "slow.pdf", mimeType: "application/pdf", size: 8) {
      try $0(bytes(4))
      await gate.answer()
      try await Task.sleep(for: .seconds(30))
      try $0(bytes(4))
    }
  }
  try await gate.wait()
  #expect(folderContents(root.appendingPathComponent("slow")).allSatisfy { $0.hasSuffix(".part") })
  task.cancel()
  await #expect(throws: CancellationError.self) { try await task.value }
  #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("slow").path))
  #expect(await cache.totalBytes == 0)
}

@Test func lastOpenedOrderSurvivesARelaunch() async throws {
  let root = scratchRoot()
  defer { try? FileManager.default.removeItem(at: root) }
  let clock = TestClock()
  let cache = FilePreviewCache(root: root, maximumBytes: 30, clock: { clock.read() })
  for key in ["a", "b", "c"] {
    let lease = try await cache.download(key, name: "\(key).bin", mimeType: "", size: 10) {
      try $0(bytes(10))
    }
    await cache.release(lease)
    clock.tick()
  }
  if let lease = await cache.open("a") { await cache.release(lease) }
  clock.tick()
  #expect(await cache.keysByAge == ["b", "c", "a"])
  // A new launch reads the same order back from disk, and evicts by it.
  let relaunched = FilePreviewCache(root: root, maximumBytes: 30, clock: { clock.read() })
  #expect(await relaunched.keysByAge == ["b", "c", "a"])
  let d = try await relaunched.download("d", name: "d.bin", mimeType: "", size: 10) {
    try $0(bytes(10))
  }
  await relaunched.release(d)
  #expect(await relaunched.keysByAge == ["c", "a", "d"])
}

@Test func aSecondRequestForAFileDownloadingWaitsForTheSameDownload() async throws {
  let root = scratchRoot()
  defer { try? FileManager.default.removeItem(at: root) }
  let cache = FilePreviewCache(root: root)
  let gate = Gate()
  let fetches = Mutex(0)
  let fetch: @Sendable (@escaping FileChunkSink) async throws -> Void = { sink in
    fetches.withLock { $0 += 1 }
    try sink(bytes(2))
    try await gate.wait()
    try sink(bytes(2))
  }
  let first = Task { try await cache.download("k", name: "f.txt", mimeType: "", size: 4, fetch: fetch) }
  try await waitFor { await gate.waiting }
  let second = Task {
    try await cache.download("k", name: "f.txt", mimeType: "", size: 4, fetch: fetch)
  }
  try await Task.sleep(for: .milliseconds(20))
  // The second caller being cancelled doesn't stop the first's download.
  second.cancel()
  await gate.answer()
  let one = try await first.value
  let two = try await second.value
  #expect(one == two)
  #expect(fetches.withLock { $0 } == 1)
  #expect(folderContents(root.appendingPathComponent("k")) == ["f.txt"])
  // Each caller holds the file until it lets go.
  await cache.release(one)
  #expect(await cache.isPinned("k"))
  await cache.release(two)
  #expect(!(await cache.isPinned("k")))
}

@Test func roomIsMadeForDownloadsStillUnderWay() async throws {
  let root = scratchRoot()
  defer { try? FileManager.default.removeItem(at: root) }
  let clock = TestClock()
  let cache = FilePreviewCache(root: root, maximumBytes: 30, clock: { clock.read() })
  let old = try await cache.download("old", name: "o.bin", mimeType: "", size: 10) {
    try $0(bytes(10))
  }
  await cache.release(old)
  clock.tick()
  let gate = Gate()
  let slow = Task {
    try await cache.download("slow", name: "s.bin", mimeType: "", size: 15) { sink in
      try await gate.wait()
      try sink(bytes(15))
    }
  }
  try await waitFor { await gate.waiting }
  // 10 kept + 15 on the way + 10 more is over 30: the oldest kept file goes now.
  let next = try await cache.download("next", name: "n.bin", mimeType: "", size: 10) {
    try $0(bytes(10))
  }
  #expect(await cache.keysByAge == ["next"])
  await gate.answer()
  let done = try await slow.value
  #expect(await cache.totalBytes == 25)
  await cache.release(next)
  await cache.release(done)
}

@Test func aTooBigDownloadIsNotClearedAsALeftoverWhileUnderWay() async throws {
  let root = scratchRoot()
  defer { try? FileManager.default.removeItem(at: root) }
  let cache = FilePreviewCache(root: root, maximumBytes: 4)
  let gate = Gate()
  let task = Task {
    try await cache.download("big", name: "big.bin", mimeType: "", size: 8) { sink in
      try sink(bytes(4))
      try await gate.wait()
      try sink(bytes(4))
    }
  }
  try await waitFor { await gate.waiting }
  // Reading the cache meanwhile clears nothing of the download.
  #expect(await cache.totalBytes == 0)
  await gate.answer()
  let lease = try await task.value
  #expect(try Data(contentsOf: lease.url).count == 8)
  await cache.release(lease)
}

@Test func leftoverPartialFilesAreClearedWhenTheCacheIsRead() async throws {
  let root = scratchRoot()
  defer { try? FileManager.default.removeItem(at: root) }
  let folder = root.appendingPathComponent("k")
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  try bytes(3).write(to: folder.appendingPathComponent(".x.part"))
  try bytes(2).write(to: folder.appendingPathComponent("kept.txt"))
  let orphan = root.appendingPathComponent("orphan")
  try FileManager.default.createDirectory(at: orphan, withIntermediateDirectories: true)
  try bytes(3).write(to: orphan.appendingPathComponent(".y.part"))
  let cache = FilePreviewCache(root: root)
  #expect(await cache.totalBytes == 2)
  #expect(folderContents(folder) == ["kept.txt"])
  #expect(!FileManager.default.fileExists(atPath: orphan.path))
}

// MARK: Loader

@Test @MainActor func aFileOpensOneAtATimeAndIsLetGoWhenTheViewerCloses() async throws {
  let root = scratchRoot()
  defer { try? FileManager.default.removeItem(at: root) }
  let cache = FilePreviewCache(root: root)
  let loader = FilePreviewLoader(cache: cache)
  let gate = Gate()
  let size = FilePreviewLoader.progressFloor * 2
  loader.open(id: "a", key: "ka", name: "big.pdf", mimeType: "application/pdf", size: size) {
    sink in
    try sink(bytes(size / 2))
    try await gate.wait()
    try sink(bytes(size / 2))
  }
  #expect(loader.opening == "a")
  // Another file waits for the first: the tap is ignored.
  loader.open(id: "b", key: "kb", name: "other.txt", mimeType: "text/plain", size: 1) { _ in }
  #expect(loader.opening == "a")
  try await waitFor { loader.progress == 0.5 }
  #expect(await cache.isPinned("ka"))
  await gate.answer()
  try await waitFor { loader.preview != nil }
  let url = try #require(loader.preview)
  #expect(loader.opening == nil)
  #expect(loader.progress == nil)
  #expect(url.lastPathComponent == "big.pdf")
  #expect(await cache.isPinned("ka"))
  loader.closePreview()
  #expect(loader.preview == nil)
  // Let go, it stays kept but may be evicted again.
  try await waitFor { await !cache.isPinned("ka") }
  #expect(FileManager.default.fileExists(atPath: url.path))
}

@Test @MainActor func aSmallFileShowsOnlyASpinner() async throws {
  let root = scratchRoot()
  defer { try? FileManager.default.removeItem(at: root) }
  let loader = FilePreviewLoader(cache: FilePreviewCache(root: root))
  let gate = Gate()
  loader.open(id: "a", key: "k", name: "a.txt", mimeType: "text/plain", size: 10) { sink in
    try sink(bytes(5))
    try await gate.wait()
  }
  try await waitFor { loader.received == 5 }
  #expect(loader.progress == nil)
  loader.cancel()
  #expect(loader.opening == nil)
  await gate.answer()
}

@Test @MainActor func aCancelledFetchShowsNothingSaysNothingAndLeavesNothing() async throws {
  let root = scratchRoot()
  defer { try? FileManager.default.removeItem(at: root) }
  let cache = FilePreviewCache(root: root)
  let loader = FilePreviewLoader(cache: cache)
  let gate = Gate()
  loader.open(id: "a", key: "k", name: "a.pdf", mimeType: "application/pdf", size: 8) { sink in
    try sink(bytes(4))
    await gate.answer()
    try await Task.sleep(for: .seconds(30))
    try sink(bytes(4))
  }
  try await gate.wait()
  loader.cancelFetch()
  #expect(loader.opening == nil)
  try await waitFor { await !cache.isPinned("k") }
  #expect(loader.preview == nil)
  #expect(!loader.failed)
  #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("k").path))
  // The next file opens as usual.
  loader.open(id: "b", key: "k2", name: "b.txt", mimeType: "text/plain", size: 1) {
    try $0(Data("b".utf8))
  }
  try await waitFor { loader.preview != nil }
}

@Test @MainActor func aFileThatCannotBeOpenedSaysWhyAndShowsNothing() async throws {
  let root = scratchRoot()
  defer { try? FileManager.default.removeItem(at: root) }
  let loader = FilePreviewLoader(cache: FilePreviewCache(root: root))
  loader.open(id: "a", key: "k", name: "gone.pdf", mimeType: "application/pdf", size: 3) { _ in
    throw HeldFileError.notHeld
  }
  try await waitFor { loader.failed }
  #expect(loader.opening == nil)
  #expect(loader.preview == nil)
  #expect(loader.failureMessage == "Your Mac no longer keeps this file.")
  loader.open(id: "b", key: "k", name: "x.pdf", mimeType: "application/pdf", size: 3) { _ in
    throw NessaGatewayError.disconnected
  }
  try await waitFor { loader.failed && loader.opening == nil }
  #expect(loader.failureMessage == "It couldn’t be fetched from your Mac. Try again in a moment.")
  // A copy the phone can't write says so, not that the Mac failed.
  loader.open(id: "c", key: "k", name: "x.pdf", mimeType: "application/pdf", size: 3) { _ in
    throw FilePreviewError.notSaved
  }
  try await waitFor { loader.failed && loader.opening == nil }
  #expect(loader.failureMessage.contains("saved on your phone"))
  // A linked file, with no bytes anywhere, says so at once.
  loader.open(
    NessaFileAttachment(name: "linked.txt", mimeType: ""), id: "d", conversationID: "c",
    from: MessagesViewModel(
      service: MessagingService(repository: MockRepository()),
      credentials: InMemoryCredentialStore(), preferences: InMemoryChatPreferences()))
  #expect(loader.failed)
  #expect(loader.failureMessage == "This file’s contents can’t be opened on your phone.")
  #expect(folderContents(root).isEmpty)
}

// MARK: Service and domain

private actor Chunks {
  var values: [Data] = []
  func add(_ value: Data) { values.append(value) }
}

@Test func aFileCarriesItsBytesOrIsReadFromTheGatewayOnlyWhenHeld() async throws {
  let service = MessagingService(repository: MockRepository())
  let carried = NessaFileAttachment(name: "a.txt", mimeType: "text/plain", data: Data("a".utf8))
  let received = Mutex(Data())
  try await service.readFile(carried, conversationID: "c") { data in
    received.withLock { $0.append(data) }
  }
  #expect(received.withLock { $0 } == Data("a".utf8))
  let linked = NessaFileAttachment(name: "b.txt", mimeType: "text/plain")
  #expect(!FilePreviewLoader.canOpen(linked))
  await #expect(throws: HeldFileError.unavailable) {
    try await service.readFile(linked, conversationID: "c") { _ in }
  }
  // A held upload is read only by a repository that reads held files.
  let held = NessaFileAttachment(
    held: .init(
      digest: "sha256:" + String(repeating: "a", count: 64), mimeType: "text/plain", size: 1,
      name: "c.txt"))
  #expect(FilePreviewLoader.canOpen(held))
  #expect(held.name == "c.txt")
  await #expect(throws: HeldFileError.unavailable) {
    try await service.readFile(held, conversationID: "c") { _ in }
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

@Test func aTurnPointingAtALinkedFileDecodesAndShowsItsNameOnly() throws {
  // The gateway sends a linked file as its path alone; before, the whole chat failed to read.
  let json = Data(
    #"{"executionId":"t","userText":"look","status":"completed","parts":[],"attachments":[],"files":[{"path":"/Users/me/Projects/plan.md"},{"name":"own.txt","mimeType":"text/plain"}]}"#
      .utf8)
  let turn = try JSONDecoder().decode(NessaTurn.self, from: json)
  #expect(turn.files?.map(\.name) == ["plan.md", "own.txt"])
  #expect(turn.files?.first?.mimeType == "")
  #expect(turn.files?.first.map(FilePreviewLoader.canOpen) == false)
  // The phone's own shape still round-trips, its held reference included.
  let held = NessaFileAttachment(
    held: .init(
      digest: "sha256:" + String(repeating: "c", count: 64), mimeType: "text/plain", size: 2,
      name: "h.txt"))
  let again = try JSONDecoder().decode(
    NessaFileAttachment.self, from: JSONEncoder().encode(held))
  #expect(again == held)
}
