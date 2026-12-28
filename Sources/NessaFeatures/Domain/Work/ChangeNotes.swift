import Foundation

/// A person's note on lines of a changed file, before it is sent. It keeps the lines it is about,
/// so it finds them again when the agent changes the file meanwhile.
public struct ChangeNote: Identifiable, Codable, Equatable, Sendable {
  public let id: UUID
  public let path: String
  public private(set) var side: CodeLine.Side
  /// The lines' numbers on `side` when the note was last placed.
  public private(set) var first: Int
  public private(set) var last: Int
  public private(set) var quote: [String]
  public var text: String

  /// `nil` where `choice` holds no lines.
  public init?(
    id: UUID = UUID(), on choice: CodeLineChoice, of whole: [CodeLine], path: String,
    text: String = ""
  ) {
    let lines = whole.filter(choice.contains)
    guard let first = lines.first?.number(on: choice.side),
      let last = lines.last?.number(on: choice.side)
    else { return nil }
    self.id = id
    self.path = path
    side = choice.side
    self.first = first
    self.last = last
    quote = lines.map(\.text)
    self.text = text
  }

  public var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

  /// Whether both say the same about the same lines, wherever those lines are by now.
  public func saysTheSame(as other: ChangeNote) -> Bool {
    id == other.id && text == other.text && side == other.side && quote == other.quote
  }

  /// "line 3", "lines 8 to 9" or "removed line 4".
  public var lines: String {
    (side == .old ? "removed " : "") + (first == last ? "line \(first)" : "lines \(first) to \(last)")
  }

  /// Moves the note to other lines.
  public mutating func move(to choice: CodeLineChoice, of whole: [CodeLine]) {
    if let moved = ChangeNote(id: id, on: choice, of: whole, path: path, text: text) { self = moved }
  }

  /// Where its lines are now, nearest to where they were; `nil` once they are gone.
  public func place(in whole: [CodeLine]) -> CodeLineChoice? {
    let lines = whole.filter { line in
      side == .new ? line.new != nil : line.new == nil && line.old != nil
    }
    guard !quote.isEmpty, lines.count >= quote.count else { return nil }
    var best: (distance: Int, start: Int)?
    for start in 0...(lines.count - quote.count) where lines[start].text == quote[0] {
      let distance = abs((lines[start].number(on: side) ?? 0) - first)
      if let best, best.distance <= distance { continue }
      if zip(lines[start...], quote).allSatisfy({ $0.text == $1 }) { best = (distance, start) }
    }
    return best.map {
      CodeLineChoice(ids: lines[$0.start].id...lines[$0.start + quote.count - 1].id, side: side)
    }
  }
}

/// What the agent, or a pull request, is told: the person's own words, then each note with the
/// lines it is about.
public enum ChangeNotesMessage {
  static let quotedLines = 12

  public static func text(_ notes: [ChangeNote], words: String = "") -> String {
    let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
    let written = notes.filter { !$0.isEmpty }.map(text)
    return ((words.isEmpty ? [] : [words]) + written).joined(separator: "\n\n")
  }

  private static func text(_ note: ChangeNote) -> String {
    var quote = note.quote.prefix(quotedLines).joined(separator: "\n")
    if note.quote.count > quotedLines { quote += "\n…" }
    let fence = String(repeating: "`", count: max(3, longestTicks(in: quote) + 1))
    return "`\(note.path)`, \(note.lines):\n\(fence)\n\(quote)\n\(fence)\n"
      + note.text.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private static func longestTicks(in text: String) -> Int {
    var longest = 0
    var run = 0
    for byte in text.utf8 {
      run = byte == UInt8(ascii: "`") ? run + 1 : 0
      longest = max(longest, run)
    }
    return longest
  }
}
