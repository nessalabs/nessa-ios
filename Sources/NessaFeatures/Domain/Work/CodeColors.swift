import Foundation

/// What a piece of code is, for its color.
public enum CodeInk: Sendable { case plain, keyword, string, number, call, comment }

/// A piece of one line in one ink; a line's pieces joined are the line.
public struct CodePiece: Hashable, Sendable {
  public let ink: CodeInk
  public let text: String
  public init(_ ink: CodeInk, _ text: String) {
    self.ink = ink
    self.text = text
  }
}

/// Colors code line by line from what a language's words, quotes and comments look like. It
/// knows no grammar: where it can't tell, the text stays plain.
struct CodeColors: Sendable {
  private struct Span: Sendable {
    let ink: CodeInk
    let end: Int
  }
  /// What a line starts inside of.
  private enum Inside: Equatable {
    case code
    case comment
    case string([UInt8])
  }
  private let spans: [[Span]]

  /// Files longer than this are shown plain: coloring them would hold up opening them.
  static let limit = 20_000

  init(_ lines: [String], path: String) {
    guard lines.count <= Self.limit, let language = CodeLanguage(path: path) else {
      spans = []
      return
    }
    var inside = Inside.code
    spans = lines.map { Self.spans(of: Array($0.utf8), in: language, &inside) }
  }

  func pieces(_ index: Int, of text: String) -> [CodePiece] {
    guard spans.indices.contains(index) else { return [CodePiece(.plain, text)] }
    var start = text.startIndex
    var offset = 0
    return spans[index].map { span in
      let end = text.utf8.index(start, offsetBy: span.end - offset)
      defer {
        start = end
        offset = span.end
      }
      return CodePiece(span.ink, String(text[start..<end]))
    }
  }

  private static func spans(of line: [UInt8], in language: CodeLanguage, _ inside: inout Inside)
    -> [Span]
  {
    var result: [Span] = []
    var at = 0
    func add(_ ink: CodeInk, to end: Int) {
      if let last = result.last, last.ink == ink { result.removeLast() }
      result.append(Span(ink: ink, end: end))
      at = end
    }
    func stands(_ word: [UInt8], at index: Int) -> Bool {
      !word.isEmpty && line.count - index >= word.count
        && line[index..<index + word.count].elementsEqual(word)
    }
    func find(_ word: [UInt8], from index: Int, escapes: Bool) -> Int? {
      var index = index
      while index < line.count {
        if escapes, line[index] == UInt8(ascii: "\\") {
          index += 2
        } else if stands(word, at: index) {
          return index + word.count
        } else {
          index += 1
        }
      }
      return nil
    }

    while at < line.count {
      switch inside {
      case .comment:
        guard let end = find(language.blockEnd, from: at, escapes: false) else {
          add(.comment, to: line.count)
          return result
        }
        add(.comment, to: end)
        inside = .code
        continue
      case .string(let quote):
        guard let end = find(quote, from: at, escapes: true) else {
          add(.string, to: line.count)
          return result
        }
        add(.string, to: end)
        inside = .code
        continue
      case .code: break
      }
      if language.lineComments.contains(where: { stands($0, at: at) })
        && (!language.commentNeedsSpace || at == 0 || line[at - 1] == 32 || line[at - 1] == 9)
      {
        add(.comment, to: line.count)
      } else if stands(language.blockStart, at: at) {
        let start = at
        if let end = find(language.blockEnd, from: at + language.blockStart.count, escapes: false) {
          add(.comment, to: end)
        } else {
          inside = .comment
          at = start
        }
      } else if let quote = language.longQuotes.first(where: { stands($0, at: at) }) {
        if let end = find(quote, from: at + quote.count, escapes: true) {
          add(.string, to: end)
        } else {
          add(.string, to: line.count)
          inside = .string(quote)
        }
      } else if language.quotes.contains(line[at]),
        let end = find([line[at]], from: at + 1, escapes: true),
        !(language.singleQuoteIsCharacter && line[at] == UInt8(ascii: "'")
          && end - at > (line[at + 1] == UInt8(ascii: "\\") ? 12 : 6))
      {
        add(.string, to: end)
      } else if isDigit(line[at]) {
        var end = at
        while end < line.count, isWord(line[end]) || line[end] == UInt8(ascii: ".") { end += 1 }
        while line[end - 1] == UInt8(ascii: ".") { end -= 1 }
        add(.number, to: end)
      } else if isWord(line[at]) {
        var end = at
        while end < line.count, isWord(line[end]) { end += 1 }
        let word = String(decoding: line[at..<end], as: UTF8.self)
        if language.keywords.contains(language.anyCase ? word.lowercased() : word) {
          add(.keyword, to: end)
        } else if end < line.count, line[end] == UInt8(ascii: "("), language.colorsCalls {
          add(.call, to: end)
        } else {
          add(.plain, to: end)
        }
      } else {
        add(.plain, to: at + 1)
      }
    }
    return result
  }

  private static func isDigit(_ byte: UInt8) -> Bool { byte >= 48 && byte <= 57 }
  /// Bytes past ASCII are taken as letters, so no piece ends inside a character.
  private static func isWord(_ byte: UInt8) -> Bool {
    isDigit(byte) || byte >= 65 && byte <= 90 || byte >= 97 && byte <= 122 || byte == 95
      || byte == 36 || byte >= 128
  }
}

/// What tells a language's words, quotes and comments apart.
struct CodeLanguage: Sendable {
  var keywords: Set<String> = []
  var lineComments: [[UInt8]] = []
  var blockStart: [UInt8] = []
  var blockEnd: [UInt8] = []
  var quotes: [UInt8] = Array("\"'".utf8)
  /// Quotes whose text may run over several lines.
  var longQuotes: [[UInt8]] = []
  /// `'` holds one character, and stands alone elsewhere (a Rust lifetime).
  var singleQuoteIsCharacter = false
  /// `#` starts a comment only after a space, so `$#` and `a#b` don't.
  var commentNeedsSpace = false
  var anyCase = false
  var colorsCalls = true

  init?(path: String) {
    let name = path.split(separator: "/").last.map(String.init)?.lowercased() ?? ""
    let ending = name.split(separator: ".").last.map(String.init) ?? name
    guard let found = Self.byEnding[ending] else { return nil }
    self = found
  }

  private init(
    _ keywords: String, line: [String] = [], block: (String, String)? = nil,
    quotes: String = "\"'", long: [String] = [], character: Bool = false, spaced: Bool = false,
    anyCase: Bool = false, calls: Bool = true
  ) {
    self.keywords = Set(keywords.split(separator: " ").map(String.init))
    lineComments = line.map { Array($0.utf8) }
    blockStart = Array((block?.0 ?? "").utf8)
    blockEnd = Array((block?.1 ?? "").utf8)
    self.quotes = Array(quotes.utf8)
    longQuotes = long.map { Array($0.utf8) }
    singleQuoteIsCharacter = character
    commentNeedsSpace = spaced
    self.anyCase = anyCase
    colorsCalls = calls
  }

  private static let slashes = ("/*", "*/")
  private static let script = CodeLanguage(
    "import from export default function const let var return if else for while do switch case break "
      + "continue new class extends implements interface type enum namespace declare readonly public "
      + "private protected static async await yield try catch finally throw typeof instanceof in of as "
      + "satisfies keyof infer is void null undefined true false this super string number boolean any "
      + "unknown never abstract get set delete",
    line: ["//"], block: slashes, long: ["`"])
  private static let swift = CodeLanguage(
    "import func let var return if else guard for while repeat switch case default break continue in "
      + "where is as try throw throws rethrows do catch defer class struct enum protocol extension actor "
      + "init deinit self Self super nil true false public private internal fileprivate open static "
      + "final override mutating nonisolated async await some any typealias associatedtype inout lazy "
      + "weak unowned convenience required indirect subscript operator",
    line: ["//"], block: slashes, quotes: "\"", long: ["\"\"\""])
  private static let rust = CodeLanguage(
    "use mod crate pub fn let mut const static return if else for while loop match break continue in "
      + "where as impl trait struct enum type self Self super dyn move ref async await unsafe extern "
      + "true false bool str String usize isize u8 u16 u32 u64 u128 i8 i16 i32 i64 i128 f32 f64 char "
      + "Some None Ok Err Option Result Vec Box",
    line: ["//"], block: slashes, character: true)
  private static let go = CodeLanguage(
    "package import func var const type struct interface map chan return if else for range switch case "
      + "default break continue go defer select fallthrough goto nil true false string int int64 error "
      + "bool byte rune any",
    line: ["//"], block: slashes, long: ["`"])
  private static let c = CodeLanguage(
    "include define import package class struct enum union interface extends implements public private "
      + "protected static final const void int long short char float double bool boolean unsigned signed "
      + "return if else for while do switch case default break continue new delete this super null "
      + "nullptr NULL true false try catch finally throw throws using namespace template typename auto "
      + "virtual override typedef sizeof extern inline volatile abstract synchronized instanceof fun "
      + "val var when object companion data sealed suspend in is as string foreach async await",
    line: ["//"], block: slashes)
  private static let python = CodeLanguage(
    "import from def class return if elif else for while in is not and or try except finally raise "
      + "with as pass break continue lambda yield global nonlocal assert del async await None True "
      + "False self match case",
    line: ["#"], long: ["\"\"\"", "'''"])
  private static let ruby = CodeLanguage(
    "require def class module end return if elsif else unless for while until do in case when then "
      + "begin rescue ensure raise yield self nil true false and or not attr_accessor attr_reader",
    line: ["#"], spaced: true)
  private static let shell = CodeLanguage(
    "if then elif else fi for while until do done case esac in function return local export readonly "
      + "set unset exit source shift trap eval exec echo cd",
    line: ["#"], spaced: true, calls: false)
  private static let settings = CodeLanguage(
    "true false null yes no on off", line: ["#"], spaced: true, calls: false)
  private static let json = CodeLanguage(
    "true false null", line: ["//"], block: slashes, quotes: "\"", calls: false)
  private static let style = CodeLanguage(
    "important media import supports keyframes layer container root hover focus active not is where",
    block: slashes)
  private static let markup = CodeLanguage("", block: ("<!--", "-->"), quotes: "\"", calls: false)
  private static let sql = CodeLanguage(
    "select from where and or not insert into values update set delete create table index view drop "
      + "alter add column primary key foreign references unique join left right inner outer on as "
      + "order by group having limit offset union all distinct null is in exists case when then else "
      + "end begin commit rollback with returning default check text integer boolean timestamp",
    line: ["--"], block: slashes, anyCase: true)

  private static let byEnding: [String: CodeLanguage] = {
    var result: [String: CodeLanguage] = [:]
    func add(_ language: CodeLanguage, _ endings: String) {
      for ending in endings.split(separator: " ") { result[String(ending)] = language }
    }
    add(script, "ts tsx js jsx mjs cjs mts cts vue svelte")
    add(swift, "swift")
    add(rust, "rs")
    add(go, "go")
    add(c, "c h cc cpp hpp m mm cs java kt kts scala dart php proto gradle")
    add(python, "py pyi")
    add(ruby, "rb rake gemfile podfile")
    add(shell, "sh bash zsh fish dockerfile makefile mk justfile")
    add(settings, "yml yaml toml ini conf env gitignore cedar cfg")
    add(json, "json jsonc json5 lock")
    add(style, "css scss less")
    add(markup, "html htm xml svg plist")
    add(sql, "sql")
    return result
  }()
}
