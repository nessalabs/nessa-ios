import Foundation

/// Cuts markdown where reading the pieces apart gives the same blocks as reading it whole.
///
/// The one safe place is a blank line followed by plain words at the very start of a line: that
/// ends every list, quote and table before it. Code fences are followed so none is cut in two,
/// text with a link definition isn't cut at all, and text from HTML or a fence inside a list or
/// quote on is left whole.
enum MarkdownSections {
  static func split(_ markdown: String) -> [String] {
    var sections: [String] = []
    var start = markdown.startIndex
    var fence: (mark: Character, length: Int)?
    var afterBlank = false
    var hasText = false
    var line = markdown.startIndex
    lines: while line < markdown.endIndex {
      let end = markdown[line...].firstIndex(where: \.isNewline) ?? markdown.endIndex
      let text = markdown[line..<end]
      let next = end < markdown.endIndex ? markdown.index(after: end) : end
      defer { line = next }
      if let open = fence {
        if closes(text, open) { fence = nil }
        afterBlank = false
        continue
      }
      guard let first = text.first(where: { $0 != " " && $0 != "\t" }) else {
        afterBlank = true
        continue
      }
      let indented = text.first == " " || text.first == "\t"
      // Link definitions name links anywhere in the text, so it can't be cut at all.
      if definesLink(text) { return [markdown] }
      if first == "<" { break lines }
      if let opened = fenceMark(text) {
        if indented { break lines }
        fence = opened
      } else if text.contains("```") || text.contains("~~~") {
        // Inside a list item or a quote, where its end depends on what holds it.
        break lines
      } else if afterBlank, hasText, !indented, first.isLetter {
        sections.append(String(markdown[start..<line]))
        start = line
      }
      afterBlank = false
      hasText = true
    }
    // Unread text may still define a link that the sections before it use.
    if definesLink(markdown[line...]) { return [markdown] }
    sections.append(String(markdown[start...]))
    return sections
  }

  private static func fenceMark(_ line: Substring) -> (mark: Character, length: Int)? {
    let trimmed = line.drop { $0 == " " || $0 == "\t" }
    guard let mark = trimmed.first, mark == "`" || mark == "~" else { return nil }
    let length = trimmed.prefix { $0 == mark }.count
    guard length >= 3 else { return nil }
    if mark == "`", trimmed.dropFirst(length).contains("`") { return nil }
    return (mark, length)
  }

  private static func closes(_ line: Substring, _ open: (mark: Character, length: Int)) -> Bool {
    guard line.prefix(while: { $0 == " " }).count < 4 else { return false }
    let trimmed = line.drop { $0 == " " }
    let length = trimmed.prefix { $0 == open.mark }.count
    return length >= open.length
      && trimmed.dropFirst(length).allSatisfy { $0 == " " || $0 == "\t" }
  }

  private static func definesLink(_ line: Substring) -> Bool {
    line.contains("]:")
  }
}
