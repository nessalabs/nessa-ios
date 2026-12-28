import NessaDesignSystem
import SwiftUI

/// An artifact's content once it is on the phone, each kind in the way it is best read.
struct ArtifactContent: View {
  let artifact: LibraryArtifact
  let files: FilePreviewLoader
  let retry: () -> Void
  let share: () -> Void

  var body: some View {
    Group {
      if let url = files.preview {
        shown(url)
      } else if files.failed {
        WorkNotice(files.failureMessage, action: ("Try again", retry))
      } else {
        FileOpeningIndicator(progress: files.progress)
          .nessaEntrance(delay: NessaMotion.slow)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  @ViewBuilder private func shown(_ url: URL) -> some View {
    switch artifact.kind {
    case .dashboard:
      Parsed(url: url, read: DashboardReading.init) { DashboardView(reading: $0) } failed: {
        // Still a readable file.
        TextFileReader(file: TextFilePreview(url: url, name: artifact.name, kind: .json))
      }
    case .page:
      Parsed(url: url, read: { SandboxedPage.document(page: $0) }) {
        AgentPage(document: $0)
      } failed: {
        unreadable
      }
    case .image where artifact.mediaType.hasPrefix("image/svg"):
      Parsed(url: url, read: { SandboxedPage.document(drawing: $0) }) {
        AgentPage(document: $0)
      } failed: {
        unreadable
      }
    case .image:
      Parsed(url: url, read: { $0 }) { PhotoCanvas(data: $0) } failed: { unreadable }
    case .document, .text, .spreadsheet, .code, .data, .other:
      if let text = files.textPreview {
        TextFileReader(file: text)
      } else if artifact.kind == .other {
        unreadable
      } else {
        DocumentPreview(url: url)
      }
    case .word, .slides, .pdf, .video, .audio:
      DocumentPreview(url: url)
    case .archive:
      unreadable
    }
  }

  private var unreadable: some View {
    WorkNotice(
      "This can’t be shown here",
      detail: artifact.size.formatted(.byteCount(style: .file)), action: ("Share", share))
  }
}

/// A file read and made into what a view shows, off the main thread and once.
private struct Parsed<Value: Sendable, Content: View, Failed: View>: View {
  let url: URL
  let read: @Sendable (Data) throws -> Value
  @ViewBuilder let content: (Value) -> Content
  @ViewBuilder let failed: Failed
  @State private var result: Result<Value, any Error>?

  var body: some View {
    Group {
      switch result {
      case nil:
        FileOpeningIndicator().nessaEntrance(delay: NessaMotion.slow)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      case .success(let value): content(value)
      case .failure: failed
      }
    }
    .task(id: url) {
      let read = await made(from: url, read)
      if !Task.isCancelled { result = read }
    }
  }
}

/// Outside the view, whose own types can't leave the main thread.
@concurrent nonisolated private func made<Value: Sendable>(
  from url: URL, _ read: @Sendable (Data) throws -> Value
) async -> Result<Value, any Error> {
  Result { try read(Data(contentsOf: url, options: .mappedIfSafe)) }
}
