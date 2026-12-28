import Foundation

/// Reads what the gateway tells one view of a terminal: pty-runtime's protocol messages, whose
/// rows name styles told before them. A `ready` starts the styles over.
struct TerminalWire {
  private var styles: [Int: TerminalInk] = [:]

  /// Nil for what a phone has no use for; throws where the terminal can't be shown any more.
  mutating func read(_ message: Data) throws -> TerminalMessage? {
    let decoder = JSONDecoder()
    switch try decoder.decode(Kind.self, from: message).type {
    case "ready":
      let told = try decoder.decode(Ready.self, from: message)
      styles = [:]
      return .ready(TerminalFit(cols: told.cols, rows: told.rows))
    case "styles":
      for style in try decoder.decode(Styles.self, from: message).styles {
        styles[style.id] = style.ink
      }
      return nil
    case "modes":
      let told = try decoder.decode(Modes.self, from: message)
      return .modes(
        TerminalModes(
          fullScreen: told.alternate_screen, bracketedPaste: told.bracketed_paste,
          applicationCursor: told.application_cursor))
    case "frame":
      let told = try decoder.decode(Frame.self, from: message)
      return .frame(
        cursor: TerminalCursor(
          column: told.cursor.col, row: told.cursor.row, visible: told.cursor.visible),
        rows: Dictionary(told.rows.map { ($0.y, row($0)) }, uniquingKeysWith: { $1 }),
        kept: TerminalKept(total: told.total, above: told.scrollback))
    case "history":
      let told = try decoder.decode(History.self, from: message)
      return .history(
        start: told.start, rows: told.rows.map(row),
        kept: TerminalKept(total: told.total, above: told.scrollback))
    case "exit": return .ended(status: try decoder.decode(Exit.self, from: message).status)
    case "error": throw WorkRefusal(code: "terminal_not_found")
    default: return nil
    }
  }

  private func row(_ row: Row) -> TerminalRow {
    TerminalRow(
      cells: row.cells.map {
        TerminalCell(
          $0.text, width: $0.width, ink: $0.style == 0 ? .plain : styles[$0.style] ?? .plain)
      })
  }

  private struct Kind: Decodable { let type: String }
  private struct Ready: Decodable { let cols, rows: Int }
  private struct Styles: Decodable { let styles: [Style] }
  private struct Modes: Decodable {
    let alternate_screen, bracketed_paste, application_cursor: Bool
  }
  private struct Frame: Decodable {
    struct Cursor: Decodable {
      let col, row: Int
      let visible: Bool
    }
    let cursor: Cursor
    let rows: [Row]
    let total, scrollback: Int
  }
  private struct History: Decodable {
    let start, total, scrollback: Int
    let rows: [Row]
  }
  private struct Exit: Decodable { let status: Int? }
  private struct Row: Decodable {
    let y: Int
    let cells: [Cell]
  }
  /// `[text, width, style]`.
  private struct Cell: Decodable {
    let text: String
    let width, style: Int
    init(from decoder: Decoder) throws {
      var values = try decoder.unkeyedContainer()
      text = try values.decode(String.self)
      width = try values.decode(Int.self)
      style = try values.decode(Int.self)
    }
  }
  private struct Style: Decodable {
    let id: Int
    let fg, bg: [UInt8]?
    let bold, italic, faint, inverse, invisible, strikethrough: Bool?
    let underline: String?
    var ink: TerminalInk {
      var ink = TerminalInk()
      ink.foreground = Self.color(fg)
      ink.background = Self.color(bg)
      ink.bold = bold ?? false
      ink.italic = italic ?? false
      ink.faint = faint ?? false
      ink.inverse = inverse ?? false
      ink.hidden = invisible ?? false
      ink.struck = strikethrough ?? false
      ink.underlined = !["", "none"].contains(underline ?? "")
      return ink
    }
    private static func color(_ parts: [UInt8]?) -> TerminalColor? {
      guard let parts, parts.count == 3 else { return nil }
      return TerminalColor(parts[0], parts[1], parts[2])
    }
  }
}
