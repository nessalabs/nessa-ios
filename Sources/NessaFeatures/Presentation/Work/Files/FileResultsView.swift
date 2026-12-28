import NessaDesignSystem
import SwiftUI

/// What a search found: files by name, and under a file the lines that hold the words.
struct FileResultsView: View {
  let model: FilesModel
  let shown: String?
  let open: (String, Int?) -> Void

  var body: some View {
    if let failure = model.searchFailure {
      WorkNotice(failure, action: ("Try again", { Task { await model.search() } }))
    } else if let results = model.results {
      if results.groups.isEmpty {
        WorkNotice("Nothing found for “\(results.words)”")
      } else {
        list(results)
      }
    } else {
      ProgressView().tint(WorkStyle.quietInk)
        .nessaEntrance(delay: NessaMotion.slow)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  private func list(_ results: FilesModel.Results) -> some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 0) {
        ForEach(results.groups) { group in
          let name = FileName(group.path)
          Button { open(group.path, nil) } label: {
            WorkRow(name.name, detail: name.folder, chosen: group.path == shown) {
              NessaIcon(.file, size: WorkStyle.rowIcon)
            }
          }
          .buttonStyle(.nessaPress)
          ForEach(group.lines) { match in
            Button { open(group.path, match.line) } label: { FoundLine(match: match) }
              .buttonStyle(.nessaPress)
          }
        }
        if results.cut {
          Text("There are more. Add a word to narrow it down.")
            .font(WorkStyle.group)
            .foregroundStyle(WorkStyle.faintInk)
            .padding(WorkStyle.rowInset)
        }
      }
      .padding(.horizontal, NessaSpacing.xs)
      .padding(.bottom, NessaSpacing.md)
    }
    .scrollDismissesKeyboard(.immediately)
    .messagesScrollEdges()
  }
}

private struct FoundLine: View {
  let match: FileMatch

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: CodeStyle.numberGap) {
      Text(verbatim: match.line.map(String.init) ?? "")
        .foregroundStyle(CodeStyle.numberInk)
      Text(verbatim: (match.text ?? "").trimmingCharacters(in: .whitespaces))
        .foregroundStyle(WorkStyle.quietInk)
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .font(CodeStyle.font)
    .padding(.leading, WorkStyle.rowInset + WorkStyle.rowIcon + WorkStyle.rowGap)
    .padding(.trailing, WorkStyle.rowInset)
    .frame(minHeight: FilesStyle.rowHeight)
    .contentShape(Rectangle())
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Line \(match.line ?? 0), \(match.text ?? "")")
  }
}
