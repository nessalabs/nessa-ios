import Foundation
import NessaDesignSystem
import Observation
import QuickLook
import SwiftUI
import Synchronization

/// One file being shown, held open in the cache while it lives: let go, by the viewer closing
/// or the loader going away, it may be evicted again, and a temporary copy goes.
final class FilePreviewCopy: Sendable {
  let lease: FilePreviewCache.Lease
  private let cache: FilePreviewCache
  init(_ lease: FilePreviewCache.Lease, in cache: FilePreviewCache) {
    self.lease = lease
    self.cache = cache
  }
  var url: URL { lease.url }
  deinit {
    let lease = lease
    let cache = cache
    Task { await cache.release(lease) }
  }
}

/// A text-like file shown in the app's own viewer rather than Quick Look.
struct TextFilePreview: Identifiable, Equatable {
  let url: URL
  let name: String
  let kind: TextFileKind
  var id: URL { url }
}

/// Opens one file at a time to show it, in the app's text viewer when it is text-like and in
/// Quick Look otherwise: from the cache at once when it is kept,
/// otherwise streamed to disk through the cache. Which one is opening and how far it has come,
/// the file being shown, and whether the last one failed.
@MainActor
@Observable
final class FilePreviewLoader {
  /// Hands a file's bytes to the sink in order.
  typealias Fetch = @Sendable (_ sink: @escaping FileChunkSink) async throws -> Void
  /// Files at least this large show how far they have come, not only a spinner.
  static let progressFloor = 512 * 1024

  /// The file being opened, by the id its opener gave it.
  private(set) var opening: String?
  private(set) var received = 0
  private var expected: Int?
  private var copy: FilePreviewCopy?
  /// The file being shown's name, and how the text viewer reads it; nil kind for Quick Look.
  private var shown: (name: String, kind: TextFileKind?)?
  var failed = false
  private(set) var failure: (any Error)?
  @ObservationIgnored let cache: FilePreviewCache
  @ObservationIgnored private var task: Task<Void, Never>?

  init(cache: FilePreviewCache = .shared) { self.cache = cache }

  /// The file being shown, whichever viewer shows it.
  var preview: URL? { copy?.url }

  /// The file Quick Look shows: one the text viewer doesn't.
  var quickLookPreview: URL? { textPreview == nil ? preview : nil }

  /// The file the text viewer shows: markdown, plain text, code or data.
  var textPreview: TextFilePreview? {
    guard let url = copy?.url, let shown, let kind = shown.kind else { return nil }
    return TextFilePreview(url: url, name: shown.name, kind: kind)
  }

  /// How far a large file has come, 0 to 1; nil for a small or unsized one.
  var progress: Double? {
    guard opening != nil, let expected, expected >= Self.progressFloor else { return nil }
    return min(Double(received) / Double(expected), 1)
  }

  /// Opens the file kept under `key`, or fetches it into the cache, and shows it; unless
  /// another is already opening.
  func open(
    id: String, key: String, name: String, mimeType: String, size: Int, fetch: @escaping Fetch
  ) {
    guard opening == nil else { return }
    opening = id
    received = 0
    expected = size
    failed = false
    failure = nil
    let cache = cache
    task = Task {
      do {
        let lease: FilePreviewCache.Lease
        if let kept = await cache.open(key) {
          lease = kept
        } else {
          let counter = ByteCounter()
          lease = try await cache.download(key, name: name, mimeType: mimeType, size: size) {
            sink in
            try await fetch { [weak self] bytes in
              try Task.checkCancellation()
              try sink(bytes)
              let count = counter.add(bytes.count)
              Task { @MainActor in self?.advance(count, for: id) }
            }
          }
        }
        // A text-like name with binary bytes is left to Quick Look.
        var kind = TextFileKind.detect(name: name, mimeType: mimeType)
        if kind != nil, await Self.looksBinary(lease.url) { kind = nil }
        // A fetch stopped meanwhile shows nothing: nobody is looking for it.
        guard !Task.isCancelled, opening == id else {
          await cache.release(lease)
          return
        }
        opening = nil
        task = nil
        shown = (name, kind)
        copy = FilePreviewCopy(lease, in: cache)
      } catch {
        guard !Task.isCancelled, opening == id else { return }
        opening = nil
        task = nil
        if !(error is CancellationError) {
          failure = error
          failed = true
        }
      }
    }
  }

  /// Opens a chat's file through the computer's store it lives on, and shows it.
  func open(
    _ file: NessaFileAttachment, id: String, conversationID: String, from store: MessagesViewModel
  ) {
    let key =
      file.held.flatMap { FilePreviewCache.key(digest: $0.digest) }
      ?? file.data.map(FilePreviewCache.key(data:))
    guard let key else {
      failure = HeldFileError.unavailable
      failed = true
      return
    }
    open(
      id: id, key: key, name: file.name, mimeType: file.mimeType,
      size: file.held?.size ?? file.data?.count ?? 0
    ) { sink in
      try await store.readFile(file, conversationID: conversationID, into: sink)
    }
  }

  /// Whether a file's start looks binary, read off the main thread.
  @concurrent nonisolated private static func looksBinary(_ url: URL) async -> Bool {
    TextFileContent.looksBinary(at: url)
  }

  /// Whether a file's bytes can be had at all: it carries them, or the gateway holds them.
  nonisolated static func canOpen(_ file: NessaFileAttachment) -> Bool {
    file.data != nil || file.held != nil
  }

  /// Stops a fetch under way; nothing is shown for it and nothing said, and its partial file
  /// goes. A file already shown stays until its viewer closes.
  func cancelFetch() {
    task?.cancel()
    task = nil
    opening = nil
  }

  /// Stops a fetch under way and closes the viewer.
  func cancel() {
    cancelFetch()
    copy = nil
    shown = nil
  }

  /// The viewer closed: its file is let go.
  func closePreview() {
    copy = nil
    shown = nil
  }

  private func advance(_ count: Int, for id: String) {
    guard opening == id else { return }
    received = max(received, count)
  }

  /// What the failure alert says.
  var failureMessage: String {
    if failure as? FilePreviewError == .notSaved {
      return "It couldn’t be saved on your phone to show it. Free up some space and try again."
    }
    switch failure as? HeldFileError {
    case .notHeld: return "Your Mac no longer keeps this file."
    case .unavailable: return "This file’s contents can’t be opened on your phone."
    case .integrity: return "What arrived wasn’t the file your Mac sent. Try again in a moment."
    case nil: return "It couldn’t be fetched from your Mac. Try again in a moment."
    }
  }
}

/// Bytes counted as they arrive, from whichever context hands them.
private final class ByteCounter: Sendable {
  private let total = Mutex(0)
  func add(_ count: Int) -> Int { total.withLock { $0 += count; return $0 } }
}

extension EnvironmentValues {
  /// The one file loader of the chat on screen, shared by its file bubbles so that only one
  /// file opens at a time; nil outside a chat.
  @Entry var filePreviews: FilePreviewLoader? = nil
}

extension View {
  /// Shows `loader`'s file full screen: markdown, plain text, code and data in the app's text
  /// viewer, everything else (documents, pictures, Office files) in Quick Look; and says so
  /// when a file couldn't be opened. A fetch still under way when the view goes away is
  /// stopped.
  func filePreview(_ loader: FilePreviewLoader) -> some View {
    modifier(FilePreviewPresentation(loader: loader))
  }
}

private struct FilePreviewPresentation: ViewModifier {
  @Bindable var loader: FilePreviewLoader
  func body(content: Content) -> some View {
    content
      .quickLookPreview(
        Binding(get: { loader.quickLookPreview }, set: { if $0 == nil { loader.closePreview() } })
      )
      .nessaFullScreenCover(
        item: Binding(get: { loader.textPreview }, set: { if $0 == nil { loader.closePreview() } })
      ) { file in
        TextFileViewer(file: file)
      }
      .alert("Couldn’t open the file", isPresented: $loader.failed) {
        Button("OK", role: .cancel) {}
      } message: {
        Text(loader.failureMessage)
      }
      // Only the fetch: presenting the viewer full screen can itself make the view disappear,
      // and an open viewer's file is let go when it closes or when the loader goes away.
      .onDisappear { loader.cancelFetch() }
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
