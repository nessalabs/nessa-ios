import NessaDesignSystem
import SwiftUI

extension View {
  /// The dark box exact text stands in.
  func exactGround() -> some View {
    padding(.horizontal, StepsStyle.exactHorizontal)
      .padding(.vertical, StepsStyle.exactVertical)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        StepsStyle.exactFill,
        in: RoundedRectangle(cornerRadius: StepsStyle.exactRadius, style: .continuous))
  }
}

/// Text exactly as it was given. A long one says so and opens in place: nothing is cut off
/// without a word.
struct ExactText: View {
  let text: String
  @State private var whole = false

  var body: some View {
    let long =
      text.count > StepsStyle.exactCharacters
      || text.reduce(0) { $1.isNewline ? $0 + 1 : $0 } >= StepsStyle.exactLines
    VStack(alignment: .leading, spacing: 0) {
      Text(text).font(StepsStyle.exact).lineSpacing(StepsStyle.exactLeading)
        .lineLimit(long && !whole ? StepsStyle.exactLines : nil)
        .textSelection(.enabled)
        .exactGround()
      if long && !whole { ShowAllButton { whole = true } }
    }
  }
}

/// One file's change as its lines. They carry no numbers: the agent gives the piece it changed,
/// not where in the file it stands.
struct ExactChange: View {
  let change: NessaTool.Change
  @State private var lines: [CodeLine]?
  @State private var whole = false

  var body: some View {
    let shown = lines.map { whole ? $0[...] : $0.prefix(StepsStyle.changedLines) } ?? []
    VStack(alignment: .leading, spacing: 0) {
      LazyVStack(alignment: .leading, spacing: 0) {
        ForEach(shown) { row($0) }
      }
      .padding(.vertical, StepsStyle.exactVertical)
      .frame(maxWidth: .infinity, minHeight: StepsStyle.rowHeight, alignment: .leading)
      .background(StepsStyle.exactFill)
      .clipShape(RoundedRectangle(cornerRadius: StepsStyle.exactRadius, style: .continuous))
      .textSelection(.enabled)
      if let lines, lines.count > shown.count { ShowAllButton { whole = true } }
      if change.cut {
        Text("The rest is on your computer")
          .font(WorkStyle.rowDetail).foregroundStyle(WorkStyle.faintInk)
          .padding(.top, NessaSpacing.xs)
      }
    }
    .task(id: change) { lines = await Self.read(change) }
  }

  @ViewBuilder private func row(_ line: CodeLine) -> some View {
    if line.kind == .gap {
      Text("\(line.text) unchanged lines").font(WorkStyle.rowDetail)
        .foregroundStyle(WorkStyle.faintInk)
        .padding(.horizontal, StepsStyle.exactHorizontal)
        .padding(.vertical, NessaSpacing.xxs)
    } else {
      Text(line.text.isEmpty ? " " : line.text).font(CodeStyle.font)
        .foregroundStyle(line.kind == .same ? WorkStyle.quietInk : WorkStyle.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, StepsStyle.exactHorizontal)
        .padding(.vertical, CodeStyle.linePadding)
        .background(
          line.kind == .added
            ? WorkStyle.addedFill : line.kind == .removed ? WorkStyle.removedFill : .clear)
        .accessibilityLabel(
          line.kind == .same
            ? line.text : (line.kind == .added ? "Added, " : "Removed, ") + line.text)
    }
  }

  @concurrent private static func read(_ change: NessaTool.Change) async -> [CodeLine] {
    LineDiff.lines(old: change.before ?? "", new: change.after)
  }
}

private struct ShowAllButton: View {
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      Text("Show all").font(StepsStyle.line).foregroundStyle(WorkStyle.quietInk)
        .frame(maxWidth: .infinity, minHeight: StepsStyle.lineHeight)
        .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
  }
}
