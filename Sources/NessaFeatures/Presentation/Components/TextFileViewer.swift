import NessaDesignSystem
import SwiftUI

/// A text-like file read in the app instead of Quick Look, over the whole screen: the file name
/// heads it, with close and share.
struct TextFileViewer: View {
  let file: TextFilePreview
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      TextFileReader(file: file)
        .messagesAmbientGround()
        .navigationTitle(file.name)
        #if os(iOS)
          .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button { dismiss() } label: { Label("Close", systemImage: "xmark") }
          }
          ToolbarItem(placement: .primaryAction) {
            ShareLink(item: file.url) { Label("Share", systemImage: "square.and.arrow.up") }
          }
        }
    }
    .preferredColorScheme(.dark)
  }
}

/// A text-like file's content: markdown drawn as a document, plain text and logs wrapped at a
/// readable size, code and data monospaced with line numbers (JSON pretty-printed). It reads the
/// file off the main thread and draws it lazily, block by block or line by line, so a large log
/// opens at once; past `TextFileContent`'s bounds it shows the start and says so.
struct TextFileReader: View {
  let file: TextFilePreview
  @State private var loaded: Loaded?

  enum Loaded {
    case markdown([MarkdownBlock], TextFileContent.Truncation?)
    case lines([String], numbered: Bool, TextFileContent.Truncation?)
    case empty
    case failed
  }

  var body: some View {
    content
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .task(id: file) {
        // Structured, so leaving the file cancels the read.
        let result = await Self.load(file)
        if let result, !Task.isCancelled { loaded = result }
      }
  }

  @ViewBuilder private var content: some View {
    switch loaded {
    case nil:
      ProgressView().tint(MessagesStyle.secondary)
    case .failed:
      message("This file couldn’t be read.")
    case .empty:
      message("This file is empty.")
    case .markdown(let blocks, let truncation):
      reader(truncation) {
        LazyVStack(alignment: .leading, spacing: NessaDocumentStyle.blockSpacing) {
          ForEach(blocks) { block in
            MarkdownBlockView(
              block: block, editorial: true, isFirst: block.id == 0, levelledHeadings: true)
          }
        }
        .font(NessaDocumentStyle.body)
      }
    case .lines(let lines, let numbered, let truncation):
      reader(truncation) {
        if numbered {
          SourceLines(lines: lines)
        } else {
          LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(lines.indices, id: \.self) { index in
              Text(lines[index].isEmpty ? " " : lines[index])
                .font(TextFileStyle.prose)
                .foregroundStyle(TextFileStyle.ink)
                .lineSpacing(TextFileStyle.proseLineSpacing)
                .padding(.vertical, TextFileStyle.proseLineSpacing / 2)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
          }
        }
      }
    }
  }

  /// The scrolling reading column, with the note under a file shown only in part.
  private func reader<Body: View>(
    _ truncation: TextFileContent.Truncation?, @ViewBuilder body: () -> Body
  ) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: NessaSpacing.lg) {
        body()
        if let truncation {
          Text(Self.note(truncation))
            .font(TextFileStyle.note)
            .foregroundStyle(TextFileStyle.noteInk)
            .frame(maxWidth: .infinity, alignment: .center)
            .multilineTextAlignment(.center)
        }
      }
      .textSelection(.enabled)
      .padding(.horizontal, TextFileStyle.horizontal)
      .padding(.vertical, TextFileStyle.vertical)
    }
    .messagesScrollEdges()
  }

  private func message(_ text: String) -> some View {
    Text(text).font(MessagesStyle.body).foregroundStyle(MessagesStyle.secondary)
  }

  /// What the note under a file shown only in part says.
  nonisolated static func note(_ truncation: TextFileContent.Truncation) -> String {
    switch truncation {
    case .lines(let count):
      return "Showing the first \(count.formatted()) lines. Share the file to see all of it."
    case .bytes(let count):
      return "Showing the first \(count.formatted(.byteCount(style: .file))). "
        + "Share the file to see all of it."
    }
  }

  /// Reads and lays out the file off the main thread; nil when cancelled, the viewer having
  /// closed or moved to another file.
  @concurrent nonisolated static func load(_ file: TextFilePreview) async -> Loaded? {
    let content: TextFileContent
    do {
      content = try TextFileContent.read(file.url, as: file.kind)
    } catch is CancellationError {
      return nil
    } catch {
      return .failed
    }
    switch file.kind {
    case .markdown:
      let blocks = MarkdownBlocks.parse(content.text)
      if Task.isCancelled { return nil }
      return blocks.isEmpty ? .empty : .markdown(blocks, content.truncation)
    case _ where content.lines.isEmpty:
      return .empty
    case .plain:
      return .lines(content.lines, numbered: false, content.truncation)
    case .json, .source:
      return .lines(content.lines, numbered: true, content.truncation)
    }
  }
}

/// Code or data line by line, wrapped, each beside its number in a quiet gutter.
private struct SourceLines: View {
  let lines: [String]

  var body: some View {
    // As wide as the last number, in the text size the reader chose.
    let widest = String(lines.count)
    LazyVStack(alignment: .leading, spacing: TextFileStyle.sourceLineSpacing) {
      ForEach(lines.indices, id: \.self) { index in
        HStack(alignment: .firstTextBaseline, spacing: TextFileStyle.gutterGap) {
          Text(widest)
            .hidden()
            .overlay(alignment: .trailing) { Text(String(index + 1)) }
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(TextFileStyle.gutterInk)
            .accessibilityHidden(true)
          Text(lines[index].isEmpty ? " " : lines[index])
            .foregroundStyle(TextFileStyle.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(TextFileStyle.source)
      }
    }
  }
}
