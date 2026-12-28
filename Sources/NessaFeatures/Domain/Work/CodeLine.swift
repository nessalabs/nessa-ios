import Foundation

/// One line of a file or of a change, as every code view draws it.
public struct CodeLine: Identifiable, Hashable, Sendable {
  public enum Kind: Hashable, Sendable { case same, added, removed, gap }
  /// Which version of the file a line, or a choice of lines, is in.
  public enum Side: String, Codable, Sendable { case old, new }
  /// The line's place among all the lines, the folded ones too, so opening a gap moves nobody.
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

  public func number(on side: Side) -> Int? { side == .new ? new : old }

  /// A whole file's lines.
  public static func file(_ text: String) -> [CodeLine] {
    split(text).enumerated().map {
      CodeLine(
        id: $0.offset, kind: .same, old: nil, new: $0.offset + 1, text: withoutReturn($0.element))
    }
  }

  /// Split at each newline byte: "\r\n" is one `Character`, which a split by "\n" would miss.
  static func split(_ text: String) -> [String] {
    guard !text.isEmpty else { return [] }
    var lines = text.utf8.split(separator: 10, omittingEmptySubsequences: false)
      .map { String(Substring($0)) }
    if lines.last == "" { lines.removeLast() }
    return lines
  }

  static func withoutReturn(_ line: String) -> String {
    line.utf8.last == 13 ? String(decoding: line.utf8.dropLast(), as: UTF8.self) : line
  }
}

/// Lines a person picked, all on one side: from a tap on one line to a tap on another. Picking
/// across a change takes the new lines; only picking removed lines alone takes the old ones.
public struct CodeLineChoice: Equatable, Sendable {
  public let ids: ClosedRange<Int>
  public let side: CodeLine.Side

  public init(ids: ClosedRange<Int>, side: CodeLine.Side) {
    self.ids = ids
    self.side = side
  }

  /// `nil` where there is no line to pick, only a gap.
  public init?(from first: Int, to last: Int, in lines: [CodeLine]) {
    let ids = min(first, last)...max(first, last)
    let picked = lines.filter { ids.contains($0.id) && $0.kind != .gap }
    guard !picked.isEmpty else { return nil }
    self.init(ids: ids, side: picked.contains { $0.new != nil } ? .new : .old)
  }

  public func contains(_ line: CodeLine) -> Bool {
    ids.contains(line.id) && line.kind != .gap && line.number(on: side) != nil
  }
}

/// Turns two versions of a file, or a unified patch, into lines to show.
public enum LineDiff {
  /// The changed lines with `context` unchanged ones around them; longer unchanged runs become
  /// one gap.
  public static func lines(old: String, new: String, context: Int = 3) -> [CodeLine] {
    folded(whole(old: old, new: new), context: context)
  }

  /// Every line of both versions, in reading order. Work grows with the lines, not with how
  /// much differs, so a rewritten file costs no more than an edited one. Call it off the main
  /// actor.
  public static func whole(old: String, new: String) -> [CodeLine] {
    let before = CodeLine.split(old)
    let after = CodeLine.split(new)
    var names: [String: Int] = [:]
    func name(_ line: String) -> Int {
      if let known = names[line] { return known }
      names[line] = names.count
      return names.count - 1
    }
    let (removed, added) = LineMatching.changes(from: before.map(name), to: after.map(name))
    var result: [CodeLine] = []
    result.reserveCapacity(max(before.count, after.count))
    func add(_ kind: CodeLine.Kind, _ old: Int?, _ new: Int?, _ text: String) {
      result.append(
        CodeLine(
          id: result.count, kind: kind, old: old.map { $0 + 1 }, new: new.map { $0 + 1 },
          text: CodeLine.withoutReturn(text)))
    }
    var i = 0
    var j = 0
    while i < before.count || j < after.count {
      if i < before.count, removed[i] {
        add(.removed, i, nil, before[i])
        i += 1
      } else if j < after.count, added[j] {
        add(.added, nil, j, after[j])
        j += 1
      } else {
        add(.same, i, j, after[j])
        i += 1
        j += 1
      }
    }
    return result
  }

  /// Hides unchanged runs further than `context` from any change behind gaps. A gap has the id
  /// of the first line it hides; those in `opened` stay open. A run too short to be worth a gap
  /// is shown.
  public static func folded(_ whole: [CodeLine], context: Int = 3, opened: Set<Int> = [])
    -> [CodeLine]
  {
    var keep = [Bool](repeating: false, count: whole.count)
    for index in whole.indices where whole[index].kind != .same {
      for near in max(0, index - context)...min(whole.count - 1, index + context) {
        keep[near] = true
      }
    }
    var result: [CodeLine] = []
    var index = 0
    while index < whole.count {
      guard !keep[index] else {
        result.append(whole[index])
        index += 1
        continue
      }
      var end = index
      while end < whole.count, !keep[end] { end += 1 }
      if end - index < shortestGap || opened.contains(whole[index].id) {
        result.append(contentsOf: whole[index..<end])
      } else {
        result.append(
          CodeLine(id: whole[index].id, kind: .gap, old: nil, new: nil, text: String(end - index)))
      }
      index = end
    }
    return result
  }

  static let shortestGap = 3

  /// The lines of one file's unified patch, as GitHub gives it: hunks only, no file header.
  public static func lines(patch: String) -> [CodeLine] {
    var result: [CodeLine] = []
    var old = 0
    var new = 0
    func add(_ kind: CodeLine.Kind, _ before: Int?, _ after: Int?, _ text: String) {
      result.append(
        CodeLine(
          id: result.count, kind: kind, old: before, new: after, text: CodeLine.withoutReturn(text)))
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

/// Which lines two versions share. Lines that stand once in each version pin the two together,
/// which keeps moved braces and blank lines from being matched across unrelated code; what is
/// left between the pins is compared exactly while it is small, and taken as rewritten when not.
enum LineMatching {
  private struct Block {
    var a: Range<Int>
    var b: Range<Int>
  }
  private static let exactLimit = 250_000

  static func changes(from a: [Int], to b: [Int]) -> (removed: [Bool], added: [Bool]) {
    var removed = [Bool](repeating: false, count: a.count)
    var added = [Bool](repeating: false, count: b.count)
    var blocks = [Block(a: 0..<a.count, b: 0..<b.count)]
    while var block = blocks.popLast() {
      while let i = block.a.first, let j = block.b.first, a[i] == b[j] {
        block.a.removeFirst()
        block.b.removeFirst()
      }
      while let i = block.a.last, let j = block.b.last, a[i] == b[j] {
        block.a.removeLast()
        block.b.removeLast()
      }
      if block.a.isEmpty || block.b.isEmpty {
        for i in block.a { removed[i] = true }
        for j in block.b { added[j] = true }
        continue
      }
      let pins = pins(in: block, a, b)
      if pins.isEmpty {
        compare(block, a, b, &removed, &added)
        continue
      }
      var i = block.a.lowerBound
      var j = block.b.lowerBound
      for pin in pins {
        blocks.append(Block(a: i..<pin.a, b: j..<pin.b))
        i = pin.a + 1
        j = pin.b + 1
      }
      blocks.append(Block(a: i..<block.a.upperBound, b: j..<block.b.upperBound))
    }
    return (removed, added)
  }

  private static func compare(
    _ block: Block, _ a: [Int], _ b: [Int], _ removed: inout [Bool], _ added: inout [Bool]
  ) {
    guard block.a.count * block.b.count <= exactLimit else {
      for i in block.a { removed[i] = true }
      for j in block.b { added[j] = true }
      return
    }
    for change in Array(b[block.b]).difference(from: Array(a[block.a])) {
      switch change {
      case .remove(let offset, _, _): removed[block.a.lowerBound + offset] = true
      case .insert(let offset, _, _): added[block.b.lowerBound + offset] = true
      }
    }
  }

  /// The longest run of lines, in order in both, that stand exactly once in each.
  private static func pins(in block: Block, _ a: [Int], _ b: [Int]) -> [(a: Int, b: Int)] {
    var seen: [Int: (a: Int, inA: Int, b: Int, inB: Int)] = [:]
    for i in block.a { seen[a[i], default: (0, 0, 0, 0)].a = i; seen[a[i]]!.inA += 1 }
    for j in block.b where seen[b[j]] != nil { seen[b[j]]!.b = j; seen[b[j]]!.inB += 1 }
    let shared = seen.values.filter { $0.inA == 1 && $0.inB == 1 }
      .map { (a: $0.a, b: $0.b) }.sorted { $0.a < $1.a }
    guard !shared.isEmpty else { return [] }
    var tails: [Int] = []
    var before = [Int?](repeating: nil, count: shared.count)
    for index in shared.indices {
      var low = 0
      var high = tails.count
      while low < high {
        let middle = (low + high) / 2
        if shared[tails[middle]].b < shared[index].b { low = middle + 1 } else { high = middle }
      }
      before[index] = low > 0 ? tails[low - 1] : nil
      if low == tails.count { tails.append(index) } else { tails[low] = index }
    }
    var result: [(a: Int, b: Int)] = []
    var at = tails.last
    while let index = at {
      result.append(shared[index])
      at = before[index]
    }
    return result.reversed()
  }
}
