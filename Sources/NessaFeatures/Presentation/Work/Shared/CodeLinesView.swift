import NessaDesignSystem
import SwiftUI

/// Lines of code or of a change with their numbers, drawn lazily so a long file scrolls as a
/// short one. Tapping a line hands back its id; `chosen` lines are lit.
struct CodeLinesView: View {
  let lines: [CodeLine]
  var chosen: ClosedRange<Int>? = nil
  var onTap: ((CodeLine) -> Void)? = nil

  var body: some View {
    let widest = String(lines.last { $0.new != nil || $0.old != nil }.map { max($0.new ?? 0, $0.old ?? 0) } ?? 0)
    ScrollView([.vertical]) {
      LazyVStack(alignment: .leading, spacing: 0) {
        ForEach(lines) { line in
          CodeLineRow(line: line, widest: widest, chosen: chosen?.contains(line.id) == true)
            .contentShape(Rectangle())
            .onTapGesture { onTap?(line) }
        }
      }
      .padding(.vertical, NessaSpacing.xs)
    }
    .messagesScrollEdges()
  }
}

private struct CodeLineRow: View {
  let line: CodeLine
  let widest: String
  let chosen: Bool

  var body: some View {
    if line.kind == .gap {
      Text("\(line.text) unchanged lines")
        .font(WorkStyle.group)
        .foregroundStyle(WorkStyle.faintInk)
        .frame(maxWidth: .infinity, minHeight: WorkStyle.fieldHeight)
    } else {
      HStack(alignment: .firstTextBaseline, spacing: NessaSpacing.xs) {
        Text(widest).hidden()
          .overlay(alignment: .trailing) { Text((line.new ?? line.old).map(String.init) ?? "") }
          .lineLimit(1)
          .fixedSize()
          .foregroundStyle(TextFileStyle.gutterInk)
          .accessibilityHidden(true)
        Text(mark)
          .foregroundStyle(line.kind == .added ? WorkStyle.addedInk : WorkStyle.removedInk)
          .accessibilityLabel(line.kind == .added ? "Added" : line.kind == .removed ? "Removed" : "")
        Text(line.text.isEmpty ? " " : line.text)
          .foregroundStyle(TextFileStyle.ink)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      .font(TextFileStyle.source)
      .padding(.horizontal, NessaSpacing.sm)
      .padding(.vertical, 1)
      .background(ground)
    }
  }

  private var mark: String {
    switch line.kind {
    case .added: "+"
    case .removed: "−"
    case .same, .gap: " "
    }
  }
  private var ground: Color {
    if chosen { return WorkStyle.chosenLineFill }
    switch line.kind {
    case .added: return WorkStyle.addedFill
    case .removed: return WorkStyle.removedFill
    case .same, .gap: return .clear
    }
  }
}
