import Foundation

/// Code ready to show: its lines, which of them are folded away, and their colors. Making one
/// reads the whole text, so it is made off the main actor; opening a gap only folds again.
public struct CodeDocument: Sendable {
  /// The lines to show, folded runs as gaps.
  public private(set) var lines: [CodeLine]
  /// Every line, folded ones too. A line's id is its index here.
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

  /// Opens whatever hides `id`, so the line can be scrolled to.
  public mutating func reveal(_ id: Int) {
    guard folds, let gap = lines.last(where: { $0.id <= id }), gap.kind == .gap else { return }
    open(gap)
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
      result.append(CodePiece(piece.ink, text.replacingOccurrences(of: "\t", with: "  ")))
    }
    return result
  }
  static let longestLine = 2_000
}
