import Foundation

/// One line of a terminal, by a name that stays with it as it moves off the screen.
public struct TerminalLine: Identifiable, Hashable, Sendable {
  public let id: Int
  public let row: TerminalRow
  /// Which numbering its name belongs to.
  public var numbering: Int { id / TerminalDisplay.baseStep }
}

/// A cell of a terminal, by the name of its line.
public struct TerminalPlace: Equatable, Sendable {
  public let line: Int
  public let column: Int
}

/// What a phone shows of one terminal, built up from its messages: the rows kept above the
/// screen as far as they were read, and the screen itself.
///
/// The computer numbers kept rows from the oldest it still has, so the numbers shift when it
/// drops some. A count that went down, or a new size, starts the kept rows over.
public struct TerminalDisplay: Equatable, Sendable {
  public static let page = 200

  public private(set) var fit = TerminalFit(cols: 0, rows: 0)
  public private(set) var modes = TerminalModes()
  public private(set) var cursor = TerminalCursor(column: 0, row: 0, visible: false)
  public private(set) var ended = false
  public private(set) var exitStatus: Int?
  /// Set once the first whole screen arrived.
  public private(set) var ready = false
  private var screen: [TerminalRow] = []
  private var past: [TerminalRow] = []
  private var pastStart = 0
  private var above = 0
  private var known = false
  private var reading: Range<Int>?
  /// How many earlier rows fit one answer; an answer holds fewer where they are long.
  private var earlierPage = Self.page
  /// Added to a row's number to name it; moved on when the numbers start over.
  private var base = 0
  fileprivate static let baseStep = 1_000_000_000

  public init() {}

  /// Which numbering the lines' names belong to.
  public var numbering: Int { base }

  public mutating func take(_ message: TerminalMessage) {
    switch message {
    case .ready(let size):
      if size != fit {
        if ready { restart() }
        fit = size
        screen = (0..<size.rows).map { $0 < screen.count ? screen[$0] : .empty }
      }
    case .modes(let modes): self.modes = modes
    case .frame(let cursor, let rows, let kept):
      self.cursor = cursor
      for (place, row) in rows where screen.indices.contains(place) { screen[place] = row }
      count(kept)
      ready = true
    case .history(let start, let rows, let kept):
      take(rows, from: start)
      count(kept)
    case .ended(let status):
      ended = true
      exitStatus = status
    }
  }

  private mutating func restart() {
    past = []
    known = false
    reading = nil
    base += Self.baseStep
  }

  private mutating func count(_ kept: TerminalKept) {
    guard !modes.fullScreen else { return }
    if known, kept.above < pastStart + past.count { restart() }
    above = kept.above
    if !known {
      pastStart = max(0, above - Self.page)
      known = true
    } else if above - (pastStart + past.count) > Self.page * 2, reading == nil {
      // Far more ran by than anyone reads: go on from the newest page.
      restart()
      known = true
      pastStart = above - Self.page
    }
  }

  private mutating func take(_ rows: [TerminalRow], from start: Int) {
    guard let asked = reading, asked.lowerBound == start else { return }
    reading = nil
    if start == pastStart + past.count {
      past += rows.prefix(asked.count)
    } else if start < pastStart {
      guard start + rows.count >= pastStart else {
        earlierPage = max(1, rows.count)
        return
      }
      past = rows.prefix(pastStart - start) + past
      pastStart = start
    }
  }

  /// The kept rows to ask for next, if any: what left the screen since the last read, or with
  /// `earlier` the page before the oldest one shown. One read is under way at a time.
  public mutating func nextRead(earlier: Bool) -> Range<Int>? {
    guard known, reading == nil, !modes.fullScreen else { return nil }
    let end = pastStart + past.count
    if end < above {
      reading = end..<min(above, end + Self.page)
    } else if earlier, pastStart > 0 {
      reading = max(0, pastStart - earlierPage)..<pastStart
    }
    return reading
  }

  /// Drops the oldest kept rows of a long follow; they can be read again.
  public mutating func letGo(over most: Int = 1000, keeping: Int = 400) {
    guard past.count > most, reading == nil else { return }
    pastStart += past.count - keeping
    past.removeFirst(past.count - keeping)
  }

  /// A read that got no answer can be asked again.
  public mutating func readFailed() { reading = nil }

  /// The lines to draw, oldest first, without the screen's empty foot.
  public func lines() -> [TerminalLine] {
    let start = base + above
    let shown = screen.prefix(shownRows).enumerated().map {
      TerminalLine(id: start + $0.offset, row: withCursor($0.element, at: $0.offset))
    }
    guard !modes.fullScreen else { return shown }
    return past.enumerated().map { TerminalLine(id: base + pastStart + $0.offset, row: $0.element) }
      + shown
  }

  private var cursorShown: Bool { cursor.visible && !ended }
  private var shownRows: Int {
    let written = (screen.lastIndex { !$0.isEmpty } ?? -1) + 1
    return min(screen.count, max(written, cursorShown ? cursor.row + 1 : 0))
  }
  private func withCursor(_ row: TerminalRow, at place: Int) -> TerminalRow {
    cursorShown && place == cursor.row ? row.showingCursor(at: cursor.column) : row
  }

  /// Where what is typed now appears, if the terminal writes it out.
  public var typingPlace: TerminalPlace {
    TerminalPlace(line: base + above + cursor.row, column: cursor.column)
  }

  /// The line a full-screen program works on, while it shows its cursor.
  public var workedLine: Int? { modes.fullScreen && cursorShown ? typingPlace.line : nil }

  /// Whether the terminal wrote `text` out from `place` on. It doesn't for a password, and one
  /// that stands elsewhere on the screen, or in what is written below, says nothing.
  public func wrote(_ text: String, at place: TerminalPlace) -> Bool {
    let row = place.line - base
    let rows: ArraySlice<TerminalRow>
    if row >= above {
      rows = screen.dropFirst(row - above)
    } else if row >= pastStart, !modes.fullScreen {
      rows = past.dropFirst(row - pastStart) + screen
    } else {
      return false
    }
    guard let start = rows.first?.text(from: place.column), !start.isEmpty else { return false }
    var written = start
    for row in rows.dropFirst() where written.count < text.count { written += row.text }
    return written.hasPrefix(text)
  }

  /// Everything shown, as text.
  public var text: String {
    ((modes.fullScreen ? [] : past) + screen).map(\.text)
      .joined(separator: "\n").trimmingCharacters(in: .newlines)
  }
}

extension [TerminalLine] {
  /// The lines someone reading back keeps in front of them while the terminal goes on: `self`
  /// with only what was read in above it since.
  public func keepingPlace(in newest: [TerminalLine]) -> [TerminalLine] {
    guard let first, let from = newest.firstIndex(where: { $0.id == first.id }) else { return self }
    return newest[..<from] + self
  }
}
