import CryptoKit
import Foundation
import Synchronization
import UniformTypeIdentifiers

/// Why a file fetched to show was not kept.
enum FilePreviewError: Error, Equatable {
  /// Its bytes could not be written on the phone.
  case notSaved
}

/// Receives a file's bytes in order, a range at a time.
typealias FileChunkSink = @Sendable (Data) throws -> Void

/// A bounded on-disk cache of the files the phone has opened to show, under
/// Caches/FilePreviews: each in a folder named by its key (its digest), under its own name so
/// Quick Look knows its type. When a new file wouldn't fit `maximumBytes`, the files opened
/// longest ago go first; a file open or downloading is never evicted. A file larger than the
/// whole cache is kept in a temporary folder only while it is shown. Bytes arrive in a
/// `.part` file that becomes the file only once it is whole, and goes on cancel or failure.
actor FilePreviewCache {
  /// The most the cache keeps on disk.
  static let maximumBytes = 200 * 1024 * 1024
  /// The longest file name the file system takes, in UTF-8 bytes.
  static let maximumNameBytes = 255
  /// An extension longer than this is read as part of the name, not as a type.
  static let maximumExtensionBytes = 32
  /// The folder of temporary copies, which never counts as a cached file.
  static let temporaryFolder = ".temporary"

  static let shared = FilePreviewCache(
    root: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("FilePreviews", isDirectory: true))

  /// One file the cache can show, held open until it is released.
  struct Lease: Sendable, Equatable {
    let key: String
    let url: URL
    /// Not kept: removed when released.
    let temporary: Bool
  }

  private struct Entry {
    let url: URL
    let size: Int
    var opened: Date
  }

  let root: URL
  let maximumBytes: Int
  private let clock: @Sendable () -> Date
  private var entries: [String: Entry]?
  /// Keys open or downloading, and how many times.
  private var pins: [String: Int] = [:]

  init(
    root: URL, maximumBytes: Int = FilePreviewCache.maximumBytes,
    clock: @escaping @Sendable () -> Date = { .now }
  ) {
    self.root = root
    self.maximumBytes = maximumBytes
    self.clock = clock
  }

  /// The key a file is cached under: its digest, or the digest of the bytes it carries.
  nonisolated static func key(digest: String) -> String? {
    let hex = String(digest.dropFirst(7))
    guard digest.hasPrefix("sha256:"), hex.count == 64,
      hex.allSatisfy({ "0123456789abcdef".contains($0) })
    else { return nil }
    return hex
  }
  nonisolated static func key(data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }

  /// The bytes on disk of the files kept, not counting temporary copies.
  var totalBytes: Int { index().values.reduce(0) { $0 + $1.size } }

  /// The keys kept, opened longest ago first.
  var keysByAge: [String] { index().sorted { $0.value.opened < $1.value.opened }.map(\.key) }

  /// The file kept under `key`, opened now and held open until released; nil if not kept.
  func open(_ key: String) -> Lease? {
    var entries = index()
    guard var entry = entries[key] else { return nil }
    guard FileManager.default.fileExists(atPath: entry.url.path) else {
      entries[key] = nil
      self.entries = entries
      return nil
    }
    entry.opened = clock()
    entries[key] = entry
    self.entries = entries
    try? FileManager.default.setAttributes(
      [.modificationDate: entry.opened], ofItemAtPath: entry.url.deletingLastPathComponent().path)
    pins[key, default: 0] += 1
    return Lease(key: key, url: entry.url, temporary: false)
  }

  /// Downloads a file through `fetch`, which hands its bytes to the sink in order, and keeps
  /// it, making room first; held open until released. A file too big for the cache is kept
  /// only while shown. On any failure the partial file goes and nothing is kept.
  func download(
    _ key: String, name: String, mimeType: String, size: Int,
    fetch: @Sendable (_ sink: @escaping FileChunkSink) async throws -> Void
  ) async throws -> Lease {
    let temporary = size > maximumBytes
    let folder =
      temporary
      ? root.appendingPathComponent(Self.temporaryFolder, isDirectory: true)
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
      : root.appendingPathComponent(key, isDirectory: true)
    let final = folder.appendingPathComponent(Self.fileName(name: name, mimeType: mimeType))
    let part = folder.appendingPathComponent(".\(UUID().uuidString).part")
    pins[key, default: 0] += 1
    do {
      if !temporary { makeRoom(for: size) }
      let file = try ChunkFile(creating: part, in: folder)
      do {
        try await fetch { try file.append($0) }
        try file.close()
      } catch {
        try? file.close()
        throw error
      }
      try Task.checkCancellation()
      if FileManager.default.fileExists(atPath: final.path) {
        try FileManager.default.removeItem(at: final)
      }
      do { try FileManager.default.moveItem(at: part, to: final) } catch {
        throw FilePreviewError.notSaved
      }
    } catch {
      try? FileManager.default.removeItem(at: part)
      if temporary || index()[key] == nil {
        try? FileManager.default.removeItem(at: folder)
      }
      unpin(key)
      throw error
    }
    if !temporary {
      var entries = index()
      entries[key] = Entry(url: final, size: size, opened: clock())
      self.entries = entries
    }
    return Lease(key: key, url: final, temporary: temporary)
  }

  /// The lease is let go: its file may be evicted again, and a temporary copy goes.
  func release(_ lease: Lease) {
    unpin(lease.key)
    if lease.temporary {
      try? FileManager.default.removeItem(at: lease.url.deletingLastPathComponent())
    }
  }

  /// Whether `key` is open or downloading now.
  func isPinned(_ key: String) -> Bool { pins[key] != nil }

  private func unpin(_ key: String) {
    guard let count = pins[key] else { return }
    pins[key] = count > 1 ? count - 1 : nil
  }

  /// Evicts the files opened longest ago, never one pinned, until `size` more fits.
  private func makeRoom(for size: Int) {
    var entries = index()
    var total = entries.values.reduce(0) { $0 + $1.size }
    for (key, entry) in entries.sorted(by: { $0.value.opened < $1.value.opened }) {
      guard total + size > maximumBytes else { break }
      guard pins[key] == nil else { continue }
      try? FileManager.default.removeItem(at: entry.url.deletingLastPathComponent())
      entries[key] = nil
      total -= entry.size
    }
    self.entries = entries
  }

  /// The files kept, read from disk once: each key's folder holds its file, last opened when
  /// the folder last changed. Leftover partial files and temporary copies are cleared.
  private func index() -> [String: Entry] {
    if let entries { return entries }
    var found: [String: Entry] = [:]
    let manager = FileManager.default
    try? manager.removeItem(at: root.appendingPathComponent(Self.temporaryFolder))
    let folders =
      (try? manager.contentsOfDirectory(
        at: root, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
    for folder in folders where folder.lastPathComponent != Self.temporaryFolder {
      let opened =
        (try? folder.resourceValues(forKeys: [.contentModificationDateKey]))?
        .contentModificationDate ?? .distantPast
      let files = (try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))
        ?? []
      for file in files where file.lastPathComponent.hasSuffix(".part") {
        try? manager.removeItem(at: file)
      }
      guard let file = files.first(where: { !$0.lastPathComponent.hasSuffix(".part") }),
        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
      else {
        try? manager.removeItem(at: folder)
        continue
      }
      found[folder.lastPathComponent] = Entry(url: file, size: size, opened: opened)
    }
    entries = found
    return found
  }

  /// The name a file is kept under: its own name made safe for one path component, with the
  /// extension its type gives when the name has none, so Quick Look knows the type, and its
  /// base shortened so the whole fits `maximumNameBytes`.
  nonisolated static func fileName(name: String, mimeType: String) -> String {
    let unsafe = CharacterSet(charactersIn: "/:\\").union(.controlCharacters)
    var safe = String(
      String.UnicodeScalarView(name.unicodeScalars.map { unsafe.contains($0) ? "-" : $0 })
    ).trimmingCharacters(in: .whitespacesAndNewlines)
    while safe.hasPrefix(".") { safe.removeFirst() }
    if safe.isEmpty { safe = "File" }
    if (safe as NSString).pathExtension.isEmpty,
      let ext = UTType(mimeType: mimeType.lowercased())?.preferredFilenameExtension
    {
      safe += "." + ext
    }
    return fitted(safe)
  }

  /// `name` with its base cut, at a whole character, so that it and its extension fit.
  nonisolated static func fitted(_ name: String) -> String {
    guard name.utf8.count > maximumNameBytes else { return name }
    var ext = (name as NSString).pathExtension
    var base = (name as NSString).deletingPathExtension
    if ext.utf8.count > maximumExtensionBytes {
      ext = ""
      base = name
    }
    let suffix = ext.isEmpty ? "" : "." + ext
    let budget = maximumNameBytes - suffix.utf8.count
    var cut = ""
    var bytes = 0
    for character in base {
      let size = String(character).utf8.count
      guard bytes + size <= budget else { break }
      cut.append(character)
      bytes += size
    }
    return (cut.isEmpty ? "File" : cut) + suffix
  }
}

/// A partial file being written a range at a time, from whichever context hands the bytes.
final class ChunkFile: Sendable {
  private let handle: Mutex<FileHandle?>
  init(creating url: URL, in folder: URL) throws {
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
        throw FilePreviewError.notSaved
      }
      handle = Mutex(try FileHandle(forWritingTo: url))
    } catch {
      throw FilePreviewError.notSaved
    }
  }
  func append(_ data: Data) throws {
    try handle.withLock { handle in
      guard let handle else { throw FilePreviewError.notSaved }
      do { try handle.write(contentsOf: data) } catch { throw FilePreviewError.notSaved }
    }
  }
  func close() throws {
    try handle.withLock { handle in
      defer { handle = nil }
      do { try handle?.close() } catch { throw FilePreviewError.notSaved }
    }
  }
}
