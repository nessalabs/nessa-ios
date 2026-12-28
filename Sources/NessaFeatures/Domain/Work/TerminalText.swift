import Foundation

public struct TerminalColor: Hashable, Sendable {
  public let red, green, blue: UInt8
  public init(_ red: UInt8, _ green: UInt8, _ blue: UInt8) {
    self.red = red
    self.green = green
    self.blue = blue
  }
}

/// How a stretch of a terminal's text is drawn. A missing color is the screen's own.
public struct TerminalInk: Hashable, Sendable {
  public var foreground: TerminalColor?
  public var background: TerminalColor?
  public var bold = false
  public var italic = false
  public var faint = false
  public var inverse = false
  public var hidden = false
  public var struck = false
  public var underlined = false
  public init() {}
  public static let plain = TerminalInk()
  /// Whether a space in it leaves a mark.
  var marksSpaces: Bool { background != nil || inverse || underlined || struck }
}

public struct TerminalRun: Hashable, Sendable {
  public var text: String
  public let ink: TerminalInk
  public init(_ text: String, _ ink: TerminalInk = .plain) {
    self.text = text
    self.ink = ink
  }
}

/// One cell of a terminal's grid. A wide character fills its own cell and the next one, which
/// comes with `width` 0.
public struct TerminalCell: Equatable, Sendable {
  public let text: String
  public let width: Int
  public let ink: TerminalInk
  public init(_ text: String, width: Int = 1, ink: TerminalInk = .plain) {
    self.text = text
    self.width = width
    self.ink = ink
  }
}

/// One row of a terminal: its text in stretches of one ink, without the empty end.
public struct TerminalRow: Hashable, Sendable {
  public let runs: [TerminalRun]
  /// The columns of wide characters, each of which takes two.
  private let wide: [Int]
  public static let empty = TerminalRow([])

  public init(_ runs: [TerminalRun]) {
    self.runs = runs
    wide = []
  }

  public init(cells: [TerminalCell]) {
    var end = cells.count
    while end > 0, cells[end - 1].isBlank { end -= 1 }
    var runs: [TerminalRun] = []
    var wide: [Int] = []
    for (column, cell) in cells[..<end].enumerated() where cell.width > 0 {
      if cell.width > 1 { wide.append(column) }
      let text = cell.text.isEmpty ? " " : cell.text
      if runs.last?.ink == cell.ink {
        runs[runs.count - 1].text += text
      } else {
        runs.append(TerminalRun(text, cell.ink))
      }
    }
    self.runs = runs
    self.wide = wide
  }

  public var text: String { runs.map(\.text).joined() }
  public var isEmpty: Bool { runs.isEmpty }

  /// What stands in the row from `column` on.
  public func text(from column: Int) -> String { String(text.dropFirst(characters(before: column))) }
  private func characters(before column: Int) -> Int { column - wide.filter { $0 < column }.count }

  /// The row with the cell at `column` turned around, where the cursor stands.
  public func showingCursor(at column: Int) -> TerminalRow {
    var place = characters(before: column)
    var shown: [TerminalRun] = []
    var placed = false
    for run in runs {
      guard !placed, place < run.text.count else {
        if !placed { place -= run.text.count }
        shown.append(run)
        continue
      }
      let at = run.text.index(run.text.startIndex, offsetBy: place)
      let after = run.text.index(after: at)
      if at > run.text.startIndex { shown.append(TerminalRun(String(run.text[..<at]), run.ink)) }
      shown.append(TerminalRun(String(run.text[at]), run.ink.turned))
      if after < run.text.endIndex {
        shown.append(TerminalRun(String(run.text[after...]), run.ink))
      }
      placed = true
    }
    if !placed {
      if place > 0 { shown.append(TerminalRun(String(repeating: " ", count: place))) }
      shown.append(TerminalRun(" ", TerminalInk.plain.turned))
    }
    return TerminalRow(shown)
  }
}

extension TerminalCell {
  fileprivate var isBlank: Bool {
    width == 0 || ((text.isEmpty || text == " ") && !ink.marksSpaces)
  }
}
extension TerminalInk {
  fileprivate var turned: TerminalInk {
    var ink = self
    ink.inverse.toggle()
    return ink
  }
}

public struct TerminalCursor: Hashable, Sendable {
  public let column: Int
  public let row: Int
  public let visible: Bool
  public init(column: Int, row: Int, visible: Bool = true) {
    self.column = column
    self.row = row
    self.visible = visible
  }
}

/// What a program asked of the keyboard and the screen.
public struct TerminalModes: Hashable, Sendable {
  /// A full-screen program is running: rows keep their columns and nothing is kept above.
  public var fullScreen = false
  public var bracketedPaste = false
  public var applicationCursor = false
  public init(
    fullScreen: Bool = false, bracketedPaste: Bool = false, applicationCursor: Bool = false
  ) {
    self.fullScreen = fullScreen
    self.bracketedPaste = bracketedPaste
    self.applicationCursor = applicationCursor
  }
}

/// How many rows a terminal keeps, and how many of them are above its screen.
public struct TerminalKept: Hashable, Sendable {
  public let total: Int
  public let above: Int
  public init(total: Int, above: Int) {
    self.total = total
    self.above = above
  }
}

/// One thing a shown terminal says.
public enum TerminalMessage: Equatable, Sendable {
  case ready(TerminalFit)
  case modes(TerminalModes)
  /// The screen's rows that changed, by their place on it.
  case frame(cursor: TerminalCursor, rows: [Int: TerminalRow], kept: TerminalKept)
  case history(start: Int, rows: [TerminalRow], kept: TerminalKept)
  case ended(status: Int?)
}

extension TerminalRow {
  public struct Link: Equatable, Sendable {
    /// Its place in the row's text, in characters.
    public let place: Range<Int>
    public let url: URL
  }

  /// The web addresses in the row, without the punctuation after them.
  public var links: [Link] {
    let text = text
    guard text.contains("://") else { return [] }
    var found: [Link] = []
    var from = text.startIndex
    while let match = text.range(
      of: #"https?://[^\s"'<>`│|]+"#, options: .regularExpression, range: from..<text.endIndex)
    {
      from = match.upperBound
      var address = text[match]
      while let last = address.last, ".,;:!?)]}".contains(last) {
        if last == ")", address.filter({ $0 == ")" }).count <= address.filter({ $0 == "(" }).count {
          break
        }
        address.removeLast()
      }
      guard let url = URL(string: String(address)), url.host != nil else { continue }
      let start = text.distance(from: text.startIndex, to: match.lowerBound)
      found.append(Link(place: start..<(start + address.count), url: url))
    }
    return found
  }
}
