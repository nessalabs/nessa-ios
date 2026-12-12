import Foundation
import NessaDesignSystem
import Observation
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

/// The temporary copies Quick Look shows: each file in a folder of its own under one root, so
/// it keeps its real name and extension, and goes with its folder once it is closed.
enum FilePreviewFiles {
  /// Copies older than this are left from a viewer that never closed cleanly.
  static let staleAge: TimeInterval = 60 * 60

  static var defaultRoot: URL {
    FileManager.default.temporaryDirectory.appendingPathComponent(
      "FilePreviews", isDirectory: true)
  }

  /// The name a copy is written under: the file's own name made safe for one path component,
  /// with the extension its type gives when the name has none, so Quick Look knows the type.
  static func fileName(name: String, mimeType: String) -> String {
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
    return safe
  }

  /// Writes `data` as a copy to show, in a new folder under `root`, after clearing copies
  /// left there long ago.
  static func write(_ data: Data, name: String, mimeType: String, in root: URL, now: Date = .now)
    throws -> URL
  {
    sweep(root, olderThan: now.addingTimeInterval(-staleAge))
    let folder = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let url = folder.appendingPathComponent(fileName(name: name, mimeType: mimeType))
    do {
      try data.write(to: url, options: .atomic)
    } catch {
      try? FileManager.default.removeItem(at: folder)
      throw error
    }
    return url
  }

  /// Removes a copy written by `write`, with its folder; nothing outside `root`.
  static func remove(_ url: URL, root: URL) {
    let folder = url.deletingLastPathComponent().standardizedFileURL
    guard folder.deletingLastPathComponent().path == root.standardizedFileURL.path else { return }
    try? FileManager.default.removeItem(at: folder)
  }

  /// Removes the folders under `root` last changed before `cutoff`.
  static func sweep(_ root: URL, olderThan cutoff: Date) {
    let folders =
      (try? FileManager.default.contentsOfDirectory(
        at: root, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
    for folder in folders {
      let changed = (try? folder.resourceValues(forKeys: [.contentModificationDateKey]))?
        .contentModificationDate
      if (changed ?? .distantPast) < cutoff { try? FileManager.default.removeItem(at: folder) }
    }
  }
}

/// Fetches one file at a time to show it in Quick Look: which one is opening and how far it
/// has come, the copy being shown, and whether the last one failed. Closing the viewer
/// removes the copy.
@MainActor
@Observable
final class FilePreviewLoader {
  typealias Fetch = @Sendable (_ progress: @escaping @Sendable (Int) -> Void) async throws -> Data
  /// Files at least this large show how far they have come, not only a spinner.
  static let progressFloor = 512 * 1024

  /// The file being fetched, by the id its opener gave it.
  private(set) var opening: String?
  private(set) var received = 0
  private var expected: Int?
  /// The copy Quick Look shows.
  private(set) var preview: URL?
  var failed = false
  private(set) var failure: (any Error)?
  @ObservationIgnored let root: URL
  @ObservationIgnored private var task: Task<Void, Never>?

  init(root: URL = FilePreviewFiles.defaultRoot) { self.root = root }

  /// How far a large file has come, 0 to 1; nil for a small or unsized one.
  var progress: Double? {
    guard opening != nil, let expected, expected >= Self.progressFloor else { return nil }
    return min(Double(received) / Double(expected), 1)
  }

  /// Fetches the file and shows it, unless another is already opening.
  func open(id: String, name: String, mimeType: String, size: Int?, fetch: @escaping Fetch) {
    guard opening == nil else { return }
    opening = id
    received = 0
    expected = size
    failed = false
    failure = nil
    let root = root
    task = Task {
      do {
        let data = try await fetch { [weak self] count in
          Task { @MainActor in self?.advance(count, for: id) }
        }
        try Task.checkCancellation()
        let url = try await Task.detached(priority: .userInitiated) {
          try FilePreviewFiles.write(data, name: name, mimeType: mimeType, in: root)
        }.value
        guard !Task.isCancelled, opening == id else {
          FilePreviewFiles.remove(url, root: root)
          return
        }
        opening = nil
        show(url)
      } catch {
        guard opening == id else { return }
        opening = nil
        if !(error is CancellationError) {
          failure = error
          failed = true
        }
      }
    }
  }

  /// Fetches a chat's file through the computer's store it lives on, and shows it.
  func open(
    _ file: NessaFileAttachment, id: String, conversationID: String, from store: MessagesViewModel
  ) {
    open(
      id: id, name: file.name, mimeType: file.mimeType, size: file.held?.size ?? file.data?.count
    ) { [weak store] progress in
      guard let store else { throw CancellationError() }
      return try await store.fileData(
        for: file, conversationID: conversationID, progress: progress)
    }
  }

  /// Whether a file's bytes can be had at all: it carries them, or the gateway holds them.
  nonisolated static func canOpen(_ file: NessaFileAttachment) -> Bool {
    file.data != nil || file.held != nil
  }

  /// Stops a fetch under way and closes the viewer.
  func cancel() {
    task?.cancel()
    task = nil
    opening = nil
    show(nil)
  }

  /// The viewer closed: its copy goes.
  func closePreview() { show(nil) }

  private func show(_ url: URL?) {
    if let old = preview, old != url { FilePreviewFiles.remove(old, root: root) }
    preview = url
  }

  private func advance(_ count: Int, for id: String) {
    guard opening == id else { return }
    received = max(received, count)
  }

  /// What the failure alert says.
  var failureMessage: String {
    switch failure as? HeldFileError {
    case .notHeld: "Your Mac no longer keeps this file."
    case .unavailable: "This file’s contents can’t be opened on your phone."
    default: "It couldn’t be fetched from your Mac. Try again in a moment."
    }
  }
}

extension View {
  /// Shows `loader`'s file full screen in Quick Look, which renders documents, pictures, text,
  /// code and Office files and offers share, and says so when a file couldn't be fetched.
  func filePreview(_ loader: FilePreviewLoader) -> some View {
    modifier(FilePreviewPresentation(loader: loader))
  }
}

private struct FilePreviewPresentation: ViewModifier {
  @Bindable var loader: FilePreviewLoader
  func body(content: Content) -> some View {
    content
      .quickLookPreview(
        Binding(get: { loader.preview }, set: { if $0 == nil { loader.closePreview() } })
      )
      .alert("Couldn’t open the file", isPresented: $loader.failed) {
        Button("OK", role: .cancel) {}
      } message: {
        Text(loader.failureMessage)
      }
  }
}

/// A spinner for a file being fetched, with how far it has come when it is large.
struct FileOpeningIndicator: View {
  var progress: Double?
  var body: some View {
    HStack(spacing: NessaSpacing.xxs) {
      if let progress {
        Text(progress, format: .percent.precision(.fractionLength(0)))
          .font(ArtifactsStyle.detail)
          .foregroundStyle(MessagesStyle.secondary)
          .monospacedDigit()
      }
      ProgressView().tint(MessagesStyle.secondary)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Opening")
    .accessibilityValue(
      progress.map { Text($0, format: .percent.precision(.fractionLength(0))) } ?? Text(""))
  }
}
