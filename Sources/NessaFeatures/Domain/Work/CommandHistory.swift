import Foundation

/// The commands a person ran from this phone, newest first and each once.
public struct CommandHistory: Equatable, Sendable {
  public private(set) var commands: [String] = []
  private static let most = 200

  public init() {}

  public mutating func ran(_ command: String) {
    let command = command.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !command.isEmpty, !command.contains(where: \.isNewline) else { return }
    commands.removeAll { $0 == command }
    commands.insert(command, at: 0)
    if commands.count > Self.most { commands.removeLast() }
  }

  /// The commands `typed` could become.
  public func starting(with typed: String, most: Int = 3) -> [String] {
    guard !typed.trimmingCharacters(in: .whitespaces).isEmpty else { return [] }
    return Array(commands.lazy.filter { $0.hasPrefix(typed) && $0 != typed }.prefix(most))
  }

  /// Whether the terminal wrote `command` out. It doesn't for a password, which so is never kept.
  public static func echoed(_ command: String, in lines: [TerminalLine]) -> Bool {
    lines.suffix(60).map(\.row.text).joined().contains(command)
  }
}
