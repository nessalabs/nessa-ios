import NessaDesignSystem
import SwiftUI

/// A project's folders and files, opened folders with what they hold under them.
struct FileTreeView: View {
  let rows: [ProjectFileTree.Row]
  let shown: String?
  let open: (String) -> Void
  let toggle: (String) -> Void
  /// Reads the rest of a folder, or tries again.
  let more: (String) -> Void
  let refresh: () async -> Void
  @Environment(\.workColumn) private var column

  var body: some View {
    ScrollView {
      LazyVStack(spacing: 0) {
        ForEach(rows) { row in
          switch row.kind {
          case .entry(let file, let isOpen):
            Button { file.kind == .folder ? toggle(file.path) : open(file.path) } label: {
              FileTreeRow(
                file: file, depth: row.depth, open: isOpen, chosen: file.path == shown,
                short: column == .list)
            }
            .buttonStyle(.nessaPress)
            .disabled(file.kind == .file && file.change == .deleted)
          case .reading:
            FileTreeNote(depth: row.depth) { ProgressView().tint(WorkStyle.quietInk) }
          case .more:
            FileTreeNote(depth: row.depth) { ProgressView().tint(WorkStyle.quietInk) }
              .onAppear { more(row.folder) }
          case .failed(let reason):
            Button { more(row.folder) } label: {
              FileTreeNote(depth: row.depth) { Text(reason) }
            }
            .buttonStyle(.nessaPress)
            .accessibilityHint("Tries again")
          case .empty:
            FileTreeNote(depth: row.depth) { Text(row.folder.isEmpty ? "No files here" : "Empty") }
          }
        }
      }
      .padding(.horizontal, NessaSpacing.xs)
      .padding(.bottom, NessaSpacing.md)
    }
    .refreshable { await refresh() }
    .scrollDismissesKeyboard(.immediately)
    .messagesScrollEdges()
  }
}

private struct FileTreeRow: View {
  let file: ProjectFile
  let depth: Int
  let open: Bool
  let chosen: Bool
  /// A letter for how the file changed, where the column is narrow.
  let short: Bool
  @Environment(\.dynamicTypeSize) private var textSize

  var body: some View {
    HStack(spacing: FilesStyle.gap) {
      NessaIcon(.chevronRight, size: FilesStyle.chevron)
        .foregroundStyle(WorkStyle.faintInk)
        .rotationEffect(.degrees(open ? 90 : 0))
        .opacity(file.kind == .folder ? 1 : 0)
      NessaIcon(file.kind == .folder ? .folder : .file, size: FilesStyle.icon)
        .foregroundStyle(WorkStyle.quietInk)
      Text(file.name)
        .font(WorkStyle.body)
        .foregroundStyle(gone ? WorkStyle.faintInk : WorkStyle.ink)
        .strikethrough(gone)
        .lineLimit(textSize.isAccessibilitySize ? 2 : 1)
        .truncationMode(.middle)
        .frame(maxWidth: .infinity, alignment: .leading)
      if file.kind == .file, let change = file.change {
        Text(short ? change.letter : change.word)
          .font(WorkStyle.rowDetail)
          .foregroundStyle(change.ink)
          .lineLimit(1)
          .fixedSize()
      }
    }
    .padding(.leading, FilesStyle.indent(depth, narrow: short))
    .padding(.horizontal, FilesStyle.inset)
    .frame(minHeight: FilesStyle.rowHeight)
    .background(
      chosen ? WorkStyle.chosenFill : .clear,
      in: RoundedRectangle(cornerRadius: WorkStyle.rowRadius, style: .continuous)
    )
    .contentShape(Rectangle())
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(file.name)
    .accessibilityValue(spoken)
    .accessibilityAddTraits(chosen ? .isSelected : [])
  }

  private var gone: Bool { file.change == .deleted }
  private var spoken: String {
    let what = file.kind == .folder ? (open ? "Open folder" : "Folder") : "File"
    let change = file.kind == .file ? file.change.map { ", \($0.word)" } ?? "" : ""
    return "\(what), level \(depth + 1)\(change)"
  }
}

/// What a folder says in place of a row: that it is read, empty, or couldn't be read.
private struct FileTreeNote<Content: View>: View {
  let depth: Int
  @ViewBuilder let content: Content
  @Environment(\.workColumn) private var column

  var body: some View {
    content
      .font(WorkStyle.rowDetail)
      .foregroundStyle(WorkStyle.faintInk)
      .padding(.leading, FilesStyle.indent(depth, narrow: column == .list))
      .padding(.leading, FilesStyle.inset + FilesStyle.chevron + FilesStyle.gap)
      .frame(maxWidth: .infinity, minHeight: FilesStyle.rowHeight, alignment: .leading)
      .contentShape(Rectangle())
  }
}

extension ProjectFile.Change {
  var word: String {
    switch self {
    case .added: "new"
    case .modified: "changed"
    case .deleted: "deleted"
    }
  }
  var letter: String {
    switch self {
    case .added: "A"
    case .modified: "M"
    case .deleted: "D"
    }
  }
  @MainActor var ink: Color {
    switch self {
    case .added: WorkStyle.addedInk
    case .modified: NessaColor.warning
    case .deleted: WorkStyle.removedInk
    }
  }
}
