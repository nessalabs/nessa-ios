import Foundation

/// The end of what a call answered, each line told apart by what it says: a check that held, one
/// that didn't, or the words around them.
public struct StepOutput: Sendable, Equatable {
  public enum Tone: Sendable, Equatable { case plain, quiet, passed, failed }
  public struct Line: Sendable, Equatable {
    public let text: String
    public let tone: Tone
  }
  public let lines: [Line]
  /// Lines before these, which aren't shown.
  public let earlier: Int

  public init(_ text: String, limit: Int = 200) {
    let all = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
    earlier = max(0, all.count - limit)
    let tones = all.suffix(limit).map { (String($0), Self.tone(of: $0)) }
    // Only beside marked lines is an unmarked one a detail of theirs.
    let marked = tones.contains { $0.1 != .plain }
    lines = tones.map { Line(text: $0.0, tone: marked && $0.1 == .plain ? .quiet : $0.1) }
  }

  private static func tone(of line: Substring) -> Tone {
    let words = line.drop(while: \.isWhitespace)
    if ["✓", "✔", "√", "PASS "].contains(where: words.hasPrefix) { return .passed }
    let failures = ["✗", "✘", "×", "✖", "FAIL ", "FAILED ", "error:", "Error:", "error["]
    return failures.contains(where: words.hasPrefix) ? .failed : .plain
  }
}
