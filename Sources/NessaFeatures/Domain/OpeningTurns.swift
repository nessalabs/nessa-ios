/// Which rows a chat draws in its first frame. The newest that surely fill the screen come first,
/// and the ones before them once the chat is open, so a long chat opens as fast as a short one.
public enum OpeningTurns {
  /// More lines than the tallest screen has at the smallest text.
  public static let screenful = 90
  /// How many rows join above at a time.
  public static let step = 2

  /// How many rows at the start wait, for rows of at least this many lines each.
  public static func undrawn(lines: [Int]) -> Int {
    var filled = 0
    for (index, count) in lines.enumerated().reversed() {
      filled += count
      if filled >= screenful { return index }
    }
    return 0
  }
}

extension NessaTurn {
  /// How many lines its words take at least. What else it shows only makes it taller.
  public var leastLines: Int {
    // A report shows one line, whatever it says.
    ([report == nil ? userText : ""] + joined.map(\.userText) + displayBubbles.map(\.text)).reduce(0) { $0 + Self.leastLines(of: $1) }
  }

  private static func leastLines(of text: String) -> Int {
    text.utf8.split(separator: UInt8(ascii: "\n")).reduce(0) { $0 + 1 + $1.count / 90 }
  }
}
