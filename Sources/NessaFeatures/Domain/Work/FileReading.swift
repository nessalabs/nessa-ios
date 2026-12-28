import Foundation

/// What a search found in one file: the file itself, or lines in it, in the order given.
public struct FileMatchGroup: Identifiable, Equatable, Sendable {
  public var id: String { path }
  public let path: String
  public var lines: [FileMatch]

  public static func groups(_ matches: [FileMatch]) -> [FileMatchGroup] {
    var groups: [FileMatchGroup] = []
    var places: [String: Int] = [:]
    for match in matches {
      let place = places[match.path] ?? groups.count
      if place == groups.count {
        places[match.path] = place
        groups.append(FileMatchGroup(path: match.path, lines: []))
      }
      if match.line != nil { groups[place].lines.append(match) }
    }
    return groups
  }
}

/// A path as a screen names it: the last part, and the folder it stands in.
public struct FileName: Equatable, Sendable {
  public let name: String
  /// Nil for a file that lies in no folder.
  public let folder: String?
  public init(_ path: String) {
    let parts = path.split(separator: "/")
    name = parts.last.map(String.init) ?? path
    folder = parts.count > 1 ? parts.dropLast().joined(separator: "/") : nil
  }
}

/// The lines of a file a person picked, by number from 1.
public struct LineChoice: Equatable, Sendable {
  public private(set) var lines: ClosedRange<Int>?
  public init(_ line: Int? = nil) { lines = line.map { $0...$0 } }

  /// A tap picks a line; the next one outside stretches the choice to it, one inside starts
  /// over from there, and one on the only line picked lets it go.
  public mutating func tap(_ line: Int) {
    guard let lines else {
      self.lines = line...line
      return
    }
    if lines == line...line {
      self.lines = nil
    } else if lines.contains(line) {
      self.lines = line...line
    } else {
      self.lines = min(lines.lowerBound, line)...max(lines.upperBound, line)
    }
  }

  public mutating func clear() { lines = nil }

  /// The same lines as a code view lights them; a whole file's line has its number less one as id.
  public var lit: CodeLineChoice? {
    lines.map { CodeLineChoice(ids: $0.lowerBound - 1...$0.upperBound - 1, side: .new) }
  }

  /// "line 9" or "lines 9 to 14".
  public var name: String? {
    guard let lines else { return nil }
    return lines.count == 1
      ? "line \(lines.lowerBound)" : "lines \(lines.lowerBound) to \(lines.upperBound)"
  }
}

/// The lines of an open file that hold some words, and which of them is looked at.
public struct FileFind: Equatable, Sendable {
  /// Indices into the file's lines.
  public private(set) var found: [Int]
  public private(set) var at = 0
  public init() { found = [] }

  /// `near` is the line to start from, so typing on doesn't jump back to the file's top.
  public init(_ words: String, in lines: [CodeLine], near: Int = 0) {
    guard !words.isEmpty else {
      found = []
      return
    }
    found = lines.indices.filter {
      lines[$0].text.range(of: words, options: Self.loosely) != nil
    }
    at = found.firstIndex { $0 >= near } ?? 0
  }

  private static let loosely: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

  /// Where the words stand in one line, in characters from its start.
  public static func places(of words: String, in line: String) -> [Range<Int>] {
    guard !words.isEmpty else { return [] }
    var places: [Range<Int>] = []
    var rest = line.startIndex..<line.endIndex
    while let hit = line.range(of: words, options: loosely, range: rest), !hit.isEmpty {
      let start = line.distance(from: line.startIndex, to: hit.lowerBound)
      places.append(start..<start + line.distance(from: hit.lowerBound, to: hit.upperBound))
      rest = hit.upperBound..<line.endIndex
    }
    return places
  }

  public var line: Int? { found.indices.contains(at) ? found[at] : nil }

  /// Goes to the next one, or the one before, around the ends.
  public mutating func move(_ step: Int) {
    guard !found.isEmpty else { return }
    at = ((at + step) % found.count + found.count) % found.count
  }
}

/// A question about a project's file as the agent gets it: where, the lines themselves while
/// they are few, then the person's words.
public enum FileQuestion {
  static let quotedLines = 60

  public static func text(
    _ words: String, path: String, choice: LineChoice = LineChoice(), lines: [CodeLine] = []
  ) -> String {
    guard let picked = choice.lines, let name = choice.name else { return "In `\(path)`:\n\n\(words)" }
    let place = "In `\(path)`, \(name)"
    let text = picked.count <= quotedLines
      ? lines.filter { $0.new.map(picked.contains) == true }.map(\.text) : []
    guard !text.isEmpty else { return "\(place):\n\n\(words)" }
    let fence = MarkdownFence.around(text)
    return "\(place):\n\n\(fence)\n\(text.joined(separator: "\n"))\n\(fence)\n\n\(words)"
  }
}

enum MarkdownFence {
  /// A fence longer than any run of backticks in `lines`, so none of them can close it.
  static func around(_ lines: [String]) -> String {
    var longest = 2
    for line in lines {
      var run = 0
      for character in line {
        run = character == "`" ? run + 1 : 0
        longest = max(longest, run)
      }
    }
    return String(repeating: "`", count: longest + 1)
  }
}
