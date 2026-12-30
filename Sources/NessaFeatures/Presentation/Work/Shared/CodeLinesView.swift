import NessaDesignSystem
import SwiftUI

/// Code that fills a screen and scrolls: a file or a change, drawn lazily so a long one scrolls
/// as a short one. `chosen` lines are lit, `target` is a line to bring into view, a tap hands
/// back its line, and `under` draws something below a line, such as a note on it.
struct CodeLinesView<Head: View, Under: View>: View {
  @Binding var code: CodeDocument
  var chosen: CodeLineChoice? = nil
  /// Lines that something is written about, lit as the chosen ones are.
  var noted: [CodeLineChoice] = []
  var target: Int? = nil
  /// Words being looked for, marked wherever they stand.
  var words = ""
  /// What `under` or `head` drew that is being written in: it stays whole above the keyboard.
  var writing: UUID? = nil
  var onTap: ((CodeLine) -> Void)? = nil
  @ViewBuilder let head: Head
  @ViewBuilder let under: (CodeLine) -> Under
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    ScrollViewReader { reader in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 0) {
          head
          CodeRows(
            code: $code, chosen: chosen, noted: noted, words: words, onTap: onTap, under: under)
        }
        .padding(.vertical, NessaSpacing.xs)
      }
      .messagesScrollEdges()
      .onGeometryChange(for: CGFloat.self) { $0.size.height - $0.safeAreaInsets.bottom } action: {
        before, room in
        guard let writing, room < before else { return }
        withAnimation(reduceMotion ? nil : NessaMotion.standard()) { reader.scrollTo(writing) }
      }
      .onChange(of: target, initial: true) { before, target in
        guard let target else { return }
        code.reveal(target)
        withAnimation(before == nil || reduceMotion ? nil : NessaMotion.standard()) {
          reader.scrollTo(target, anchor: .center)
        }
      }
    }
  }
}

extension CodeLinesView where Head == EmptyView, Under == EmptyView {
  init(
    _ code: Binding<CodeDocument>, chosen: CodeLineChoice? = nil, target: Int? = nil,
    onTap: ((CodeLine) -> Void)? = nil
  ) {
    self.init(code: code, chosen: chosen, target: target, onTap: onTap) {
      EmptyView()
    } under: { _ in
      EmptyView()
    }
  }
}

/// The rows alone, for a lazy stack that holds more than one file's code or words around it.
struct CodeRows<Under: View>: View {
  @Binding var code: CodeDocument
  var chosen: CodeLineChoice? = nil
  /// Lines that something is written about, lit as the chosen ones are.
  var noted: [CodeLineChoice] = []
  var words = ""
  var onTap: ((CodeLine) -> Void)? = nil
  @ViewBuilder let under: (CodeLine) -> Under

  var body: some View {
    let digits = max(CodeStyle.fewestDigits, String(code.lastNumber).count)
    ForEach(code.lines) { line in
      VStack(alignment: .leading, spacing: 0) {
        if line.kind == .gap {
          CodeGapRow(count: line.text, open: code.canOpen(line) ? { code.open(line) } : nil)
        } else {
          CodeLineRow(
            line: line, digits: digits, chosen: lit(line),
            words: words, tappable: onTap != nil, pieces: { code.pieces(of: line) }
          )
          .equatable()
          .onTapGesture { onTap?(line) }
          .allowsHitTesting(onTap != nil)
        }
        under(line)
      }
    }
    .dynamicTypeSize(...CodeStyle.largestText)
  }

  private func lit(_ line: CodeLine) -> Bool {
    chosen?.contains(line) == true || noted.contains { $0.contains(line) }
  }
}

extension CodeRows where Under == EmptyView {
  init(_ code: Binding<CodeDocument>, onTap: ((CodeLine) -> Void)? = nil) {
    self.init(code: code, onTap: onTap) { _ in EmptyView() }
  }
}

private struct CodeGapRow: View {
  let count: String
  let open: (() -> Void)?

  var body: some View {
    Button { open?() } label: {
      Text("\(count) unchanged lines")
        .font(WorkStyle.group)
        .foregroundStyle(WorkStyle.faintInk)
        .frame(maxWidth: .infinity, minHeight: CodeStyle.gapHeight)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .allowsHitTesting(open != nil)
    .accessibilityRemoveTraits(open == nil ? .isButton : [])
    .accessibilityHint(open == nil ? "" : "Shows them")
  }
}

/// Compared by what it draws, so picking a line redraws that line and not the whole screen.
private struct CodeLineRow: View, Equatable {
  let line: CodeLine
  /// As many as the longest number has, so all code starts at the same place.
  let digits: Int
  let chosen: Bool
  let words: String
  let tappable: Bool
  let pieces: () -> [CodePiece]
  @Environment(\.accessibilityDifferentiateWithoutColor) private var withoutColor

  nonisolated static func == (a: Self, b: Self) -> Bool {
    a.line == b.line && a.digits == b.digits && a.chosen == b.chosen
      && a.words == b.words && a.tappable == b.tappable
  }

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: CodeStyle.numberGap) {
      Text(verbatim: String(repeating: "0", count: digits))
        .fixedSize()
        .hidden()
        .overlay(alignment: .trailing) {
          Text(verbatim: number).foregroundStyle(numberInk).fixedSize()
        }
      Text(colored).frame(maxWidth: .infinity, alignment: .leading)
    }
    .font(CodeStyle.font)
    .padding(.leading, CodeStyle.edge)
    .padding(.trailing, CodeStyle.trailing)
    .padding(.vertical, CodeStyle.linePadding)
    // A plain background would run on under the clock beside a closed Duo's screen.
    .background(ground, ignoresSafeAreaEdges: [])
    .overlay(alignment: .leading) { edge.frame(width: CodeStyle.edge) }
    .contentShape(Rectangle())
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(spoken)
    .accessibilityAddTraits(tappable ? (chosen ? [.isButton, .isSelected] : .isButton) : [])
  }

  private var colored: AttributedString {
    var result = AttributedString()
    let drawn = pieces()
    for piece in drawn {
      var text = AttributedString(piece.text)
      text.foregroundColor = piece.ink.color
      result += text
    }
    for place in CodeDocument.places(of: words, in: drawn) {
      let start = result.index(result.startIndex, offsetByCharacters: place.lowerBound)
      let end = result.index(start, offsetByCharacters: place.count)
      result[start..<end].backgroundColor = CodeStyle.foundFill
    }
    if withoutColor { result = AttributedString(mark) + result }
    return result.characters.isEmpty ? AttributedString(" ") : result
  }

  private var number: String { (line.new ?? line.old).map(String.init) ?? "" }
  private var mark: String {
    switch line.kind {
    case .added: "+ "
    case .removed: "− "
    case .same, .gap: "  "
    }
  }
  private var spoken: String {
    let what =
      switch line.kind {
      case .added: "Added line"
      case .removed: "Removed line"
      case .same, .gap: "Line"
      }
    return "\(what) \(number), \(line.text)"
  }
  private var ground: Color {
    if chosen { return WorkStyle.chosenLineFill }
    switch line.kind {
    case .added: return WorkStyle.addedFill
    case .removed: return WorkStyle.removedFill
    case .same, .gap: return .clear
    }
  }
  private var edge: Color {
    if chosen { return CodeStyle.chosenInk }
    switch line.kind {
    case .added: return WorkStyle.addedInk
    case .removed: return WorkStyle.removedInk
    case .same, .gap: return .clear
    }
  }
  private var numberInk: Color {
    if chosen { return CodeStyle.chosenNumberInk }
    switch line.kind {
    case .added: return WorkStyle.addedInk
    case .removed: return CodeStyle.removedNumberInk
    case .same, .gap: return CodeStyle.numberInk
    }
  }
}

extension CodeInk {
  fileprivate var color: Color {
    switch self {
    case .plain: CodeStyle.ink
    case .keyword: CodeStyle.keywordInk
    case .string: CodeStyle.stringInk
    case .number: CodeStyle.numeralInk
    case .call: CodeStyle.callInk
    case .comment: CodeStyle.commentInk
    }
  }
}
