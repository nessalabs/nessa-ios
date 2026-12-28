import Foundation

/// One line of a file or of a change, as every code view draws it.
public struct CodeLine: Identifiable, Hashable, Sendable {
  public enum Kind: Hashable, Sendable { case same, added, removed, gap }
  public let id: Int
  public let kind: Kind
  /// The line's number before and after the change; a file read whole has only `new`.
  public let old: Int?
  public let new: Int?
  /// The line without its newline; for a gap, how many unchanged lines it stands for.
  public let text: String

  public init(id: Int, kind: Kind, old: Int?, new: Int?, text: String) {
    self.id = id
    self.kind = kind
    self.old = old
    self.new = new
    self.text = text
  }

  /// A whole file's lines.
  public static func file(_ text: String) -> [CodeLine] {
    split(text).enumerated().map {
      CodeLine(id: $0.offset, kind: .same, old: nil, new: $0.offset + 1, text: $0.element)
    }
  }

  static func split(_ text: String) -> [String] {
    guard !text.isEmpty else { return [] }
    var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    if lines.last == "" { lines.removeLast() }
    return lines
  }
}

/// Turns two versions of a file, or a unified patch, into lines to show.
public enum LineDiff {
  /// The changed lines with `context` unchanged ones around them; longer unchanged runs become
  /// one gap. O(N·D) in the lines and the differences, so call it off the main actor.
  public static func lines(old: String, new: String, context: Int = 3) -> [CodeLine] {
    let before = CodeLine.split(old)
    let after = CodeLine.split(new)
    let changes = after.difference(from: before)
    var removed: Set<Int> = []
    var added: Set<Int> = []
    for change in changes {
      switch change {
      case .remove(let offset, _, _): removed.insert(offset)
      case .insert(let offset, _, _): added.insert(offset)
      }
    }
    var whole: [(kind: CodeLine.Kind, old: Int?, new: Int?, text: String)] = []
    var i = 0
    var j = 0
    while i < before.count || j < after.count {
      if i < before.count, removed.contains(i) {
        whole.append((.removed, i + 1, nil, before[i]))
        i += 1
      } else if j < after.count, added.contains(j) {
        whole.append((.added, nil, j + 1, after[j]))
        j += 1
      } else {
        whole.append((.same, i + 1, j + 1, after[j]))
        i += 1
        j += 1
      }
    }
    var keep = [Bool](repeating: false, count: whole.count)
    for index in whole.indices where whole[index].kind != .same {
      for near in max(0, index - context)...min(whole.count - 1, index + context) {
        keep[near] = true
      }
    }
    var result: [CodeLine] = []
    var skipped = 0
    func closeGap() {
      guard skipped > 0 else { return }
      result.append(
        CodeLine(id: result.count, kind: .gap, old: nil, new: nil, text: String(skipped)))
      skipped = 0
    }
    for (index, line) in whole.enumerated() {
      guard keep[index] else {
        skipped += 1
        continue
      }
      closeGap()
      result.append(
        CodeLine(id: result.count, kind: line.kind, old: line.old, new: line.new, text: line.text))
    }
    closeGap()
    return result
  }

  /// The lines of one file's unified patch, as GitHub gives it: hunks only, no file header.
  public static func lines(patch: String) -> [CodeLine] {
    var result: [CodeLine] = []
    var old = 0
    var new = 0
    func add(_ kind: CodeLine.Kind, _ before: Int?, _ after: Int?, _ text: String) {
      result.append(CodeLine(id: result.count, kind: kind, old: before, new: after, text: text))
    }
    for line in CodeLine.split(patch) {
      if line.hasPrefix("@@") {
        let numbers = line.split(separator: " ").prefix(3).dropFirst().map {
          Int($0.dropFirst().split(separator: ",").first ?? "") ?? 1
        }
        guard numbers.count == 2 else { continue }
        let skipped = numbers[1] - max(new, 1)
        if skipped > 0 { add(.gap, nil, nil, String(skipped)) }
        old = numbers[0]
        new = numbers[1]
      } else if line.hasPrefix("+") {
        add(.added, nil, new, String(line.dropFirst()))
        new += 1
      } else if line.hasPrefix("-") {
        add(.removed, old, nil, String(line.dropFirst()))
        old += 1
      } else if !line.hasPrefix("\\") {
        add(.same, old, new, String(line.dropFirst()))
        old += 1
        new += 1
      }
    }
    return result
  }
}
