import NessaDesignSystem
import SwiftUI

/// A terminal's rows, the newest at the foot. It stays at the end while the reader is there, and
/// holds still while they read back.
struct TerminalOutput: View {
  let model: TerminalModel
  let onFit: (TerminalFit) -> Void
  let onOpen: (URL) -> Void
  @State private var position = ScrollPosition(edge: .bottom)
  @State private var phase = ScrollPhase.idle
  @State private var cell = CGSize.zero
  @State private var room = CGSize.zero
  @State private var keyboardUp = false
  @State private var visible: CGFloat = 0
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    ScrollViewReader { reader in
      output
        .onChange(of: Worked(line: model.workedLine, room: visible)) { _, worked in
          // Without an anchor it moves only as far as the line needs.
          if let line = worked.line { reader.scrollTo(line) }
        }
    }
  }

  private struct Worked: Equatable {
    let line: Int?
    let room: CGFloat
  }

  private var output: some View {
    ScrollView(model.modes.fullScreen ? [.vertical, .horizontal] : .vertical) {
      Group {
        if model.modes.fullScreen {
          VStack(alignment: .leading, spacing: 0) { rows }.fixedSize()
        } else {
          LazyVStack(alignment: .leading, spacing: 0) {
            rows
            if model.ended { end }
          }
          // Rows that start over, as after `clear`, would otherwise be left undrawn.
          .id(model.lines.first?.numbering)
        }
      }
      .padding(.horizontal, TerminalStyle.horizontal)
      .padding(.top, TerminalStyle.top)
      .padding(.bottom, TerminalStyle.bottom)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .scrollPosition($position)
    .defaultScrollAnchor(.bottomLeading, for: .initialOffset)
    .defaultScrollAnchor(.bottomLeading, for: .sizeChanges)
    .defaultScrollAnchor(.topLeading, for: .alignment)
    // Short output leaves nothing to scroll, so a tap does it, too.
    .nessaDragDismissesKeyboard()
    .nessaTapDismissesKeyboard()
    // Colored rows would show through a softer edge, behind the title.
    .messagesChatScrollEdges(fade: TerminalStyle.top)
    .onScrollPhaseChange { _, next, context in
      phase = next
      if !Place(context.geometry).atEnd { keepAtEnd() }
    }
    .onScrollGeometryChange(for: Place.self, of: { Place($0) }) { _, place in
      // A program's screen is all there is: nothing to read back to.
      if place.atEnd || model.modes.fullScreen {
        model.following = true
      } else if phase.isScrolling, phase != .animating {
        model.following = false
      } else {
        keepAtEnd()
      }
      model.readEarlier(!model.following && place.nearStart)
    }
    .onScrollGeometryChange(
      for: CGFloat.self,
      of: { $0.containerSize.height - $0.contentInsets.top - $0.contentInsets.bottom }
    ) { _, height in visible = height }
    .overlay(alignment: .bottomTrailing) {
      if !model.following {
        MessagesJumpToLatest {
          model.following = true
          withAnimation(reduceMotion ? nil : MessagesStyle.jumpToLatestAnimation) {
            position.scrollTo(edge: .bottom)
          }
        }
        .padding(.trailing, NessaSpacing.sm)
        .transition(.opacity)
      }
    }
    .animation(reduceMotion ? nil : NessaMotion.standard(), value: model.following)
    .background(alignment: .topLeading) { ruler }
    .onGeometryChange(for: CGSize.self, of: { $0.size }) { size in
      // The keyboard takes room for a while; the terminal keeps its rows through it.
      if !keyboardUp || size.width != room.width { room = size }
    }
    .nessaTracksKeyboardVisibility($keyboardUp)
    .onChange(of: fit) { _, fit in if let fit { onFit(fit) } }
    .dynamicTypeSize(...TerminalStyle.largestText)
    .environment(
      \.openURL,
      OpenURLAction { url in
        onOpen(url)
        return .handled
      })
  }

  /// Much output at once, or a screen that came back, can leave the end out of view.
  private func keepAtEnd() {
    if phase == .idle, model.following, !model.modes.fullScreen {
      position.scrollTo(edge: .bottom)
    }
  }

  private var rows: some View {
    ForEach(model.lines) { line in
      TerminalRowView(row: line.row).equatable()
    }
  }

  private var end: some View {
    Text(model.exitStatus.flatMap { $0 == 0 ? nil : "Ended with code \($0)" } ?? "Finished")
      .font(WorkStyle.rowDetail)
      .foregroundStyle(WorkStyle.faintInk)
      .padding(.top, NessaSpacing.sm)
  }

  /// Ten cells of the terminal's text, to know how many fit.
  private var ruler: some View {
    Text(verbatim: "0000000000")
      .font(TerminalStyle.font)
      .fixedSize()
      .hidden()
      .accessibilityHidden(true)
      .onGeometryChange(for: CGSize.self, of: { $0.size }) {
        cell = CGSize(width: $0.width / 10, height: $0.height + TerminalStyle.rowPadding * 2)
      }
  }

  private var fit: TerminalFit? {
    guard cell.width > 0, cell.height > 0, room.width > 0, room.height > 0 else { return nil }
    let width = room.width - TerminalStyle.horizontal * 2
    let height = room.height - TerminalStyle.top - TerminalStyle.bottom
    return TerminalFit(
      cols: max(Self.fewestColumns, Int(width / cell.width)),
      rows: max(Self.fewestRows, Int(height / cell.height)))
  }
  /// Programs draw badly on less; the rows wrap instead.
  private static let fewestColumns = 32
  private static let fewestRows = 10

  private struct Place: Equatable {
    let below: CGFloat
    let atEnd: Bool
    let nearStart: Bool
    init(_ geometry: ScrollGeometry) {
      below =
        geometry.contentSize.height + geometry.contentInsets.bottom
        - geometry.contentOffset.y - geometry.containerSize.height
      atEnd = below < TerminalStyle.followDistance
      nearStart = geometry.contentOffset.y < geometry.containerSize.height * 2
    }
  }
}

/// One row, drawn again only when its text changes.
struct TerminalRowView: View, Equatable {
  let row: TerminalRow

  nonisolated static func == (one: Self, other: Self) -> Bool { one.row == other.row }

  var body: some View {
    // A row with nothing in it is as tall as any other.
    Text(row.isEmpty ? AttributedString(" ") : Self.text(row))
      .font(TerminalStyle.font)
      .foregroundStyle(TerminalStyle.ink)
      .tint(TerminalStyle.ink)
      .lineSpacing(TerminalStyle.rowPadding * 2)
      .padding(.vertical, TerminalStyle.rowPadding)
      .textSelection(.enabled)
      .accessibilityHidden(row.isEmpty)
  }

  static func text(_ row: TerminalRow) -> AttributedString {
    var text = AttributedString()
    for run in row.runs { text += styled(run) }
    for link in row.links {
      let start = text.index(text.startIndex, offsetByCharacters: link.place.lowerBound)
      let end = text.index(start, offsetByCharacters: link.place.count)
      text[start..<end].link = link.url
      text[start..<end].underlineStyle = Text.LineStyle.single
    }
    return text
  }

  private static func styled(_ run: TerminalRun) -> AttributedString {
    var text = AttributedString(run.text)
    let ink = run.ink
    guard ink != .plain else { return text }
    let grounded = ink.background != nil || ink.inverse
    let words = ink.inverse ? ink.background : ink.foreground
    let ground = ink.inverse ? ink.foreground : ink.background
    let back = ground.map(color) ?? (ink.inverse ? TerminalStyle.ink : nil)
    // Words without a color of their own have to be read on the ground they were given.
    var front =
      words.map { grounded ? color($0) : wordInk($0) }
      ?? ground.map { TerminalStyle.ink(onRed: $0.red, green: $0.green, blue: $0.blue) }
      ?? (ink.inverse ? TerminalStyle.ground : TerminalStyle.ink)
    if ink.faint { front = front.opacity(TerminalStyle.faintOpacity) }
    if ink.hidden { front = .clear }
    text.foregroundColor = front
    text.backgroundColor = back
    if ink.bold || ink.italic {
      text.inlinePresentationIntent =
        ink.bold && ink.italic
        ? [.stronglyEmphasized, .emphasized] : ink.bold ? .stronglyEmphasized : .emphasized
    }
    if ink.underlined { text.underlineStyle = Text.LineStyle.single }
    if ink.struck { text.strikethroughStyle = Text.LineStyle.single }
    return text
  }

  private static func wordInk(_ color: TerminalColor) -> Color {
    TerminalStyle.wordInk(red: color.red, green: color.green, blue: color.blue)
  }
  private static func color(_ color: TerminalColor) -> Color {
    TerminalStyle.color(red: color.red, green: color.green, blue: color.blue)
  }
}
