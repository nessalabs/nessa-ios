import Foundation

/// Code ready to show: its lines, which of them are folded away, and their colors. Making one
/// reads the whole text, so it is made off the main actor; opening a gap only folds again.
public struct CodeDocument: Sendable {
  /// The lines to show, folded runs as gaps.
  public private(set) var lines: [CodeLine]
  /// Every line, folded ones too. A line's id is its index here, except in an excerpt.
  public let whole: [CodeLine]
  /// The largest line number, which the numbers' column is as wide as.
  public let lastNumber: Int
  private let folds: Bool
  private var opened: Set<Int> = []
  private let newColors: CodeColors
  private let oldColors: CodeColors?

  private init(_ whole: [CodeLine], folds: Bool, new: CodeColors, old: CodeColors?) {
    self.whole = whole
    self.folds = folds
    newColors = new
    oldColors = old
    lines = folds ? LineDiff.folded(whole) : whole
    lastNumber = whole.reduce(0) { max($0, $1.new ?? 0, $1.old ?? 0) }
  }

  /// A file read whole.
  @concurrent public static func file(_ text: String, path: String) async -> CodeDocument {
    let lines = CodeLine.file(text)
    return CodeDocument(lines, folds: false, new: CodeColors(lines.map(\.text), path: path), old: nil)
  }

  /// Two versions of a file, unchanged runs folded into gaps a tap can open.
  @concurrent public static func change(old: String, new: String, path: String) async
    -> CodeDocument
  {
    let whole = LineDiff.whole(old: old, new: new)
    return CodeDocument(
      whole, folds: true, new: CodeColors(whole.filter { $0.new != nil }.map(\.text), path: path),
      old: CodeColors(whole.filter { $0.old != nil }.map(\.text), path: path))
  }

  /// One file of GitHub's patch, whose gaps hold lines nobody sent, so they stay closed. Its
  /// colors restart at each piece of the file.
  @concurrent public static func patch(_ patch: String, path: String) async -> CodeDocument {
    let lines = LineDiff.lines(patch: patch)
    return CodeDocument(
      lines, folds: false, new: CodeColors(numbered(lines, .new), path: path),
      old: CodeColors(numbered(lines, .old), path: path))
  }

  /// A side's lines at their own numbers, the ones not sent left empty.
  private static func numbered(_ lines: [CodeLine], _ side: CodeLine.Side) -> [String] {
    let last = lines.reduce(0) { max($0, $1.number(on: side) ?? 0) }
    guard last <= CodeColors.limit else { return [] }
    var result = [String](repeating: "", count: last)
    for line in lines { if let number = line.number(on: side), number > 0 { result[number - 1] = line.text } }
    return result
  }

  /// Whether the lines a gap hides are here to be shown.
  public func canOpen(_ gap: CodeLine) -> Bool { folds && gap.kind == .gap }

  public mutating func open(_ gap: CodeLine) {
    guard canOpen(gap), opened.insert(gap.id).inserted else { return }
    lines = LineDiff.folded(whole, opened: opened)
  }

  /// Shows every line.
  public mutating func openAll() {
    guard folds else { return }
    for gap in lines where gap.kind == .gap { opened.insert(gap.id) }
    lines = LineDiff.folded(whole, opened: opened)
  }

  /// Opens whatever hides `id`, so the line can be scrolled to.
  public mutating func reveal(_ id: Int) {
    guard folds, let gap = lines.last(where: { $0.id <= id }), gap.kind == .gap else { return }
    open(gap)
  }

  /// Part of it: the lines numbered `numbers`, in the new file where it has them, with the
  /// removed ones among them; at most `limit` lines. `cut` says that some were left out.
  public func excerpt(_ numbers: ClosedRange<Int>?, limit: Int) -> (code: CodeDocument, cut: Bool) {
    var part = self
    if let numbers {
      let side: CodeLine.Side = whole.contains { $0.new != nil } ? .new : .old
      let picked = whole.filter { $0.number(on: side).map(numbers.contains) == true }
      if let first = picked.first, let last = picked.last {
        part = CodeDocument(
          Array(whole[first.id...last.id]), folds: false, new: newColors, old: oldColors)
      }
    }
    let cut = part.lines.count > limit
    if cut { part.lines = Array(part.lines.prefix(limit)) }
    return (part, cut)
  }

  /// A line as drawn: colored, tabs as two spaces, and cut where nobody reads on.
  public func pieces(of line: CodeLine) -> [CodePiece] {
    let pieces =
      if let number = line.new { newColors.pieces(number - 1, of: line.text) }
      else if let number = line.old, let oldColors { oldColors.pieces(number - 1, of: line.text) }
      else { [CodePiece(.plain, line.text)] }
    var left = Self.longestLine
    var result: [CodePiece] = []
    for piece in pieces {
      guard left > 0 else {
        result.append(CodePiece(.comment, "…"))
        break
      }
      let text = piece.text.count > left ? String(piece.text.prefix(left)) + "…" : piece.text
      left -= text.count
      result.append(CodePiece(piece.ink, Self.untabbed(text)))
    }
    return result
  }
  private static func untabbed(_ text: String) -> String {
    text.replacingOccurrences(of: "\t", with: "  ")
  }

  /// Where the words stand in a line as it is drawn, in characters from its start.
  public static func places(of words: String, in drawn: [CodePiece]) -> [Range<Int>] {
    guard !words.isEmpty else { return [] }
    return FileFind.places(of: untabbed(words), in: drawn.map(\.text).joined())
  }
  static let longestLine = 2_000
}
