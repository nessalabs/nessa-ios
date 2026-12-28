import Foundation

public enum TerminalKey: CaseIterable, Sendable { case escape, tab, up, down, interrupt }

/// What typing on the phone sends to a terminal.
public enum TerminalInput {
  public static let enter = "\r"

  public static func key(_ key: TerminalKey, modes: TerminalModes) -> String {
    switch key {
    case .escape: "\u{1B}"
    case .tab: "\t"
    case .up: modes.applicationCursor ? "\u{1B}OA" : "\u{1B}[A"
    case .down: modes.applicationCursor ? "\u{1B}OB" : "\u{1B}[B"
    case .interrupt: "\u{3}"
    }
  }

  /// Text to stand at the program's cursor. Several lines go as one paste where the program
  /// takes those, so its first line doesn't run on its own.
  public static func text(_ typed: String, modes: TerminalModes) -> String {
    let text = straightened(typed)
      .replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: "\r")
    guard text.contains("\r"), modes.bracketedPaste else { return text }
    return "\u{1B}[200~\(text.replacingOccurrences(of: "\u{1B}", with: ""))\u{1B}[201~"
  }

  /// The control character for `letter`, as holding Control with it sends; nil where there is
  /// none.
  public static func control(_ letter: Character) -> String? {
    guard let code = letter.uppercased().unicodeScalars.first?.value, letter.isASCII else {
      return nil
    }
    switch code {
    case 0x40...0x5F: return UnicodeScalar(code - 0x40).map(String.init)
    case 0x20: return "\0"
    case 0x3F: return "\u{7F}"
    default: return nil
    }
  }

  /// What was typed into the field since `before`, when that is one character.
  public static func typed(_ after: String, since before: String) -> Character? {
    guard after.count == before.count + 1 else { return nil }
    return zip(after, before).first { $0 != $1 }?.0 ?? after.last
  }

  /// The phone's keyboard and dictation write curly quotes and long dashes, which no shell reads.
  static func straightened(_ text: String) -> String {
    let plain: [Character: String] = [
      "\u{2018}": "'", "\u{2019}": "'", "\u{201C}": "\"", "\u{201D}": "\"", "\u{2014}": "--",
      "\u{2013}": "-", "\u{2026}": "...", "\u{A0}": " ",
    ]
    guard text.contains(where: { plain[$0] != nil }) else { return text }
    return text.map { plain[$0] ?? String($0) }.joined()
  }
}
