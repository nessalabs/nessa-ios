import NessaDesignSystem
import SwiftUI

/// One file of a project, to read and to ask about.
struct FileScreen: View {
  let context: WorkContext
  let project: String
  let path: String
  let line: Int?
  @State private var model: FileModel
  @State private var copies = 0
  /// For a moment after copying, so the button shows it was done.
  @State private var copied = false

  init(context: WorkContext, project: String, path: String, line: Int?) {
    self.context = context
    self.project = project
    self.path = path
    self.line = line
    _model = State(
      initialValue: context.openFiles.file(
        path, of: project, at: line, on: context.gateway, port: context.work.files))
  }

  var body: some View {
    let name = FileName(path)
    WorkScreen(title: name.name, detail: name.folder, actions: actions) {
      LoadedView(state: model.content, retry: { Task { await model.load() } }) { content in
        switch content {
        case .empty: WorkNotice("This file is empty")
        case .binary(let size):
          WorkNotice(
            "This file isn’t text", detail: size.formatted(.byteCount(style: .file)))
        case .code: reading
        }
      }
      // A keyboard covers the foot of an opened Duo's edge, where the file's buttons stand.
      .scrollDismissesKeyboard(model.finding ? .immediately : .interactively)
    } foot: {
      if model.code != nil, !model.finding {
        FileAskBar(context: context, project: project, path: path, model: model)
      }
    }
    .sensoryFeedback(.success, trigger: copies)
    .task(id: context.store.connected) { await model.load() }
  }

  @ViewBuilder private var reading: some View {
    if let document = model.document {
      FileDocumentView(blocks: document)
    } else if let code = Binding($model.code) {
      CodeLinesView(
        code: code, chosen: model.lit, target: model.target,
        words: model.finding ? model.words : "", onTap: model.tap
      ) {
        EmptyView()
      } under: { line in
        if model.cut, line.id == model.code?.lines.last?.id { FileCutNote() }
      }
      .messagesBar(edge: .top) {
        if model.finding { FileFindBar(model: model) }
      }
    }
  }

  private var actions: [NessaAction] {
    guard model.code != nil else { return [] }
    var actions = [
      NessaAction("Find in file", icon: .search, chosen: model.finding) { model.toggleFind() },
      NessaAction(
        model.choice.name.map { "Copy \($0)" } ?? "Copy file",
        icon: copied ? .check : .copy
      ) { copy() },
    ]
    if model.hasDocument {
      actions.append(
        NessaAction("Show the source", icon: .file, chosen: model.asSource) {
          if model.finding { model.toggleFind() }
          model.asSource.toggle()
        })
    }
    return actions
  }

  private func copy() {
    MessageClipboard.copy(model.copied)
    copies += 1
    copied = true
    let copy = copies
    Task {
      try? await Task.sleep(for: .seconds(1.5))
      if copy == copies { copied = false }
    }
  }
}

/// A markdown file as the document it is.
private struct FileDocumentView: View {
  let blocks: [MarkdownBlock]

  var body: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: NessaDocumentStyle.blockSpacing) {
        ForEach(blocks) { block in
          MarkdownBlockView(
            block: block, editorial: true, isFirst: block.id == 0, levelledHeadings: true)
        }
      }
      .font(NessaDocumentStyle.body)
      .textSelection(.enabled)
      .padding(.horizontal, TextFileStyle.horizontal)
      .padding(.vertical, TextFileStyle.vertical)
    }
    .messagesScrollEdges()
  }
}

private struct FileCutNote: View {
  var body: some View {
    Text(
      "The first \(ProjectFileReader.maximumBytes.formatted(.byteCount(style: .file))) of this file"
    )
    .font(WorkStyle.group)
    .foregroundStyle(WorkStyle.faintInk)
    .frame(maxWidth: .infinity, minHeight: WorkStyle.fieldHeight)
  }
}

/// Words to find in the open file, how many lines hold them, and the way through those.
private struct FileFindBar: View {
  @Bindable var model: FileModel
  @Environment(\.dynamicTypeSize) private var textSize

  var body: some View {
    Group {
      if textSize.isAccessibilitySize {
        VStack(alignment: .leading, spacing: 0) {
          HStack(spacing: 0) {
            field
            done
          }
          HStack(spacing: 0) {
            count
            Spacer(minLength: 0)
            steps
          }
        }
      } else {
        HStack(spacing: 0) {
          field
          count
          steps
          done
        }
      }
    }
    .padding(.horizontal, NessaSpacing.sm)
    .padding(.vertical, NessaSpacing.xs)
    .background(NessaColor.background)
    .task(id: model.words) { await model.search() }
  }

  private var field: some View {
    // Folding makes this anew; words already there are being read, so no keyboard comes up.
    WorkField("Find in file", text: $model.words, startsFocused: model.words.isEmpty) {
      model.move(1)
    }
  }

  @ViewBuilder private var count: some View {
    if let find = model.find, !model.words.isEmpty {
      Text(find.found.isEmpty ? "None" : "\(find.at + 1) of \(find.found.count)")
        .font(WorkStyle.rowDetail.monospacedDigit())
        .foregroundStyle(WorkStyle.quietInk)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .layoutPriority(1)
        .padding(.leading, NessaSpacing.sm)
    }
  }

  @ViewBuilder private var steps: some View {
    step("Previous", by: -1, turned: 180)
    step("Next", by: 1, turned: 0)
  }

  private var done: some View {
    Button(action: model.toggleFind) {
      Text("Done")
        .font(WorkStyle.body)
        .foregroundStyle(WorkStyle.ink)
        .fixedSize()
        .frame(minWidth: WorkStyle.fieldHeight, minHeight: WorkStyle.fieldHeight)
        .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
  }

  private func step(_ name: String, by step: Int, turned degrees: Double) -> some View {
    Button { model.move(step) } label: {
      NessaIcon(.chevronDown, size: WorkStyle.rowIcon)
        .rotationEffect(.degrees(degrees))
        .foregroundStyle(WorkStyle.ink)
        .frame(width: WorkStyle.fieldHeight, height: WorkStyle.fieldHeight)
        .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
    .disabled(model.find?.found.isEmpty != false)
    .accessibilityLabel(name)
  }
}
