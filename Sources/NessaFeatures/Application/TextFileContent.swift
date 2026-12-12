import Foundation

/// How a text-like file is read in the app's own viewer instead of Quick Look.
enum TextFileKind: Equatable, Sendable {
  /// Markdown, drawn as formatted blocks.
  case markdown
  /// Prose or a log: wrapped at a readable size.
  case plain
  /// JSON: pretty-printed when it parses, then shown as source.
  case json
  /// Code or data shown as it is: monospaced, with line numbers.
  case source

  private static let markdownExtensions: Set<String> = ["md", "markdown", "mdown", "mkd", "mkdn"]
  private static let plainExtensions: Set<String> = ["txt", "text", "log", "out"]
  private static let jsonExtensions: Set<String> = ["json", "geojson", "webmanifest"]
  private static let sourceExtensions: Set<String> = [
    "swift", "py", "js", "mjs", "cjs", "jsx", "ts", "tsx", "mts", "cts", "yaml", "yml", "toml",
    "csv", "tsv", "html", "htm", "xml", "css", "scss", "sass", "less", "sh", "bash", "zsh", "fish",
    "rb", "go", "rs", "java", "kt", "kts", "scala", "c", "h", "cc", "cpp", "cxx", "hpp", "hh", "m",
    "mm", "cs", "fs", "sql", "ini", "cfg", "conf", "properties", "graphql", "gql", "proto",
    "gradle", "lua", "php", "pl", "r", "dart", "vue", "svelte", "astro", "diff", "patch", "jsonl",
    "ndjson", "jsonc", "json5", "ex", "exs", "erl", "hs", "clj", "elm", "zig", "nim", "tf", "hcl",
    "lock", "mk", "cmake", "bat", "ps1", "vim",
  ]
  /// Files known by their whole name rather than an extension, dotfiles among them.
  private static let sourceNames: Set<String> = [
    "makefile", "dockerfile", "gemfile", "podfile", "rakefile", "procfile", "brewfile", "justfile",
    "license", "readme", ".gitignore", ".gitattributes", ".gitmodules", ".dockerignore",
    ".editorconfig", ".env", ".npmrc", ".nvmrc", ".prettierrc", ".eslintrc", ".babelrc",
    ".swift-format", ".zshrc", ".bashrc", ".bash_profile", ".profile", ".vimrc",
    ".tool-versions", ".ruby-version", ".python-version", ".node-version",
  ]
  private static let sourceMIMETypes: Set<String> = [
    "application/javascript", "application/x-javascript", "application/typescript",
    "application/xml", "application/x-yaml", "application/yaml", "application/toml",
    "application/x-sh", "application/sql", "application/graphql", "application/x-httpd-php",
  ]

  /// The viewer a file opens in, by its whole name (dotfiles), its extension, then its MIME
  /// type; nil for a file Quick Look shows better (PDF, pictures, Office, rich text, and
  /// anything unknown).
  static func detect(name: String, mimeType: String) -> TextFileKind? {
    let lowered = name.lowercased()
    // `.env.local` and the like are dotfiles too, whatever follows the name.
    if sourceNames.contains(lowered) || lowered.hasPrefix(".env.") { return .source }
    let ext = (name as NSString).pathExtension.lowercased()
    if markdownExtensions.contains(ext) { return .markdown }
    if plainExtensions.contains(ext) { return .plain }
    if jsonExtensions.contains(ext) { return .json }
    if sourceExtensions.contains(ext) { return .source }

    let mime =
      mimeType.lowercased().split(separator: ";").first.map {
        $0.trimmingCharacters(in: .whitespaces)
      } ?? ""
    switch mime {
    case "text/markdown", "text/x-markdown": return .markdown
    case "text/plain": return .plain
    case "application/json", "text/json": return .json
    // Rich text is laid out by Quick Look; an SVG is a picture.
    case "text/rtf", "text/richtext": return nil
    default: break
    }
    if mime.hasSuffix("+json") { return .json }
    if sourceMIMETypes.contains(mime) || (mime.hasSuffix("+xml") && !mime.hasPrefix("image/")) {
      return .source
    }
    // HTML, CSS, CSV, scripts and the like, shown as their source.
    return mime.hasPrefix("text/") ? .source : nil
  }
}

/// A file the viewer can't read as text: it looks like binary data.
enum TextFileError: Error, Equatable {
  case binary
}

/// A text file read for the viewer, bounded so a multi-megabyte log neither stalls reading nor
/// drawing: at most `maximumBytes` are read, at most `maximumLines` lines kept (markdown
/// included, before it is parsed), and a line longer than `maximumLineLength` is broken into
/// pieces. Reading checks for cancellation, so a viewer closed meanwhile stops it.
struct TextFileContent: Equatable, Sendable {
  static let maximumBytes = 2 * 1024 * 1024
  static let maximumLines = 5_000
  static let maximumLineLength = 2_000
  /// The most pretty-printed JSON may grow to, indentation included.
  static let maximumPrettyBytes = 2 * maximumBytes
  /// How much of a file's start is looked at to tell text from binary.
  static let sniffBytes = 8 * 1024

  /// Why only part of a file is shown.
  enum Truncation: Equatable, Sendable {
    /// The first this many lines.
    case lines(Int)
    /// The first this many bytes.
    case bytes(Int)
  }

  /// The text shown, for markdown; for the rest, the text its lines were taken from.
  let text: String
  /// The text's lines, for a file shown line by line; empty for markdown.
  let lines: [String]
  let truncation: Truncation?

  /// Reads the start of the file at `url` for a viewer of `kind`.
  static func read(_ url: URL, as kind: TextFileKind) throws -> TextFileContent {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    let data = try handle.read(upToCount: maximumBytes + 1) ?? Data()
    try Task.checkCancellation()
    return try make(data, as: kind)
  }

  /// Whether the file at `url` looks like binary data rather than text, by its start.
  static func looksBinary(at url: URL) -> Bool {
    guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
    defer { try? handle.close() }
    return looksBinary((try? handle.read(upToCount: sniffBytes)) ?? Data())
  }

  /// Text has no NUL bytes, unless it is UTF-16 (which starts with its byte-order mark); more
  /// than one in a hundred means binary data.
  static func looksBinary(_ data: Data) -> Bool {
    let sample = data.prefix(sniffBytes)
    guard !sample.isEmpty, !hasUTF16Mark(sample) else { return false }
    let nuls = sample.reduce(0) { $1 == 0 ? $0 + 1 : $0 }
    return nuls * 100 > sample.count
  }

  /// The content a viewer of `kind` shows for a file starting with `data`; more than
  /// `maximumBytes` means the file goes on.
  static func make(_ data: Data, as kind: TextFileKind) throws -> TextFileContent {
    let cut = data.count > maximumBytes
    guard var text = decode(cut ? data.prefix(maximumBytes) : data, cut: cut) else {
      throw TextFileError.binary
    }
    if cut, let lastBreak = text.lastIndex(where: \.isNewline) {
      // A partial last line would read as if the file ended mid-sentence.
      text = String(text[..<lastBreak])
    }
    var truncation: Truncation? = cut ? .bytes(maximumBytes) : nil
    try Task.checkCancellation()
    if kind == .json, !cut, let pretty = try prettyJSON(text) {
      text = pretty.text
      if pretty.truncated { truncation = .lines(maximumLines) }
    }
    if kind == .markdown {
      if let end = try endOfLines(maximumLines, in: text) {
        text = String(text[..<end])
        truncation = .lines(maximumLines)
      }
      return TextFileContent(text: text, lines: [], truncation: truncation)
    }
    let split = try lines(of: text)
    if split.truncated { truncation = .lines(maximumLines) }
    return TextFileContent(text: text, lines: split.lines, truncation: truncation)
  }

  /// `text`'s first `maximumLines` lines, found one at a time so a file of nothing but line
  /// breaks stops at the cap; empty lines kept, CRLF one break, a final break ending the last
  /// line rather than starting an empty one.
  private static func lines(of text: String) throws -> (lines: [String], truncated: Bool) {
    let body = text.last?.isNewline == true ? text.dropLast() : Substring(text)
    guard !body.isEmpty else { return ([], false) }
    var lines: [String] = []
    var start = body.startIndex
    while true {
      if lines.count >= maximumLines { return (lines, true) }
      if lines.count % 1024 == 0 { try Task.checkCancellation() }
      let end = body[start...].firstIndex(where: \.isNewline) ?? body.endIndex
      var rest = body[start..<end]
      repeat {
        let piece = rest.prefix(maximumLineLength)
        lines.append(String(piece))
        rest = rest.dropFirst(piece.count)
      } while !rest.isEmpty && lines.count < maximumLines
      if !rest.isEmpty { return (lines, true) }
      guard end < body.endIndex else { return (lines, false) }
      start = body.index(after: end)
    }
  }

  /// Where `text` should end to keep only its first `count` lines; nil when it has no more.
  private static func endOfLines(_ count: Int, in text: String) throws -> String.Index? {
    var breaks = 0
    var index = text.startIndex
    while let next = text[index...].firstIndex(where: \.isNewline) {
      breaks += 1
      if breaks % 1024 == 0 { try Task.checkCancellation() }
      let after = text.index(after: next)
      if breaks == count { return after < text.endIndex ? next : nil }
      index = after
    }
    return nil
  }

  /// The file's text: UTF-8 (a leading byte-order mark dropped), UTF-16 by its byte-order
  /// mark, else Windows-1252 or Latin-1, which read any bytes. A read stopped partway may cut
  /// the last character; it is dropped. Nil for binary data.
  static func decode(_ data: Data, cut: Bool) -> String? {
    if hasUTF16Mark(data) { return utf16(data, cut: cut) }
    if looksBinary(data) { return nil }
    let utf8Mark: [UInt8] = [0xEF, 0xBB, 0xBF]
    let bytes = data.starts(with: utf8Mark) ? Data(data.dropFirst(utf8Mark.count)) : data
    if let text = utf8(bytes, cut: cut) { return text }
    return String(data: bytes, encoding: .windowsCP1252)
      ?? String(data: bytes, encoding: .isoLatin1)
  }

  private static func hasUTF16Mark(_ data: Data) -> Bool {
    data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
  }

  private static func utf8(_ data: Data, cut: Bool) -> String? {
    var data = data
    for _ in 0...(cut ? 3 : 0) {
      if let text = String(data: data, encoding: .utf8) { return text }
      guard cut, !data.isEmpty else { break }
      data.removeLast()
    }
    return nil
  }

  private static func utf16(_ data: Data, cut: Bool) -> String? {
    var data = data
    if data.count % 2 == 1 { data.removeLast() }
    // A cut may also split a surrogate pair: one more code unit off.
    for _ in 0...(cut ? 1 : 0) {
      if let text = String(data: data, encoding: .utf16) { return text }
      guard cut, data.count >= 4 else { break }
      data.removeLast(2)
    }
    return nil
  }

  /// `text` indented two spaces a level, keys kept in their order and numbers as written; nil
  /// when it isn't JSON. Writing stops once `maximumLines` lines or `maximumPrettyBytes` bytes
  /// are out, so deep nesting can't grow into gigabytes of indentation; `truncated` says so.
  static func prettyJSON(_ text: String) throws -> (text: String, truncated: Bool)? {
    guard let data = text.data(using: .utf8),
      (try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)) != nil
    else { return nil }
    var printer = JSONPrinter(scalars: Array(text.unicodeScalars))
    let full = !printer.run()
    try Task.checkCancellation()
    return (String(printer.out), full)
  }
}

/// Re-indents JSON already known to be valid, a scalar at a time, within the output bounds.
private struct JSONPrinter {
  let scalars: [Unicode.Scalar]
  var out = String.UnicodeScalarView()
  private var written = 0
  private var lines = 1
  private var depth = 0

  init(scalars: [Unicode.Scalar]) { self.scalars = scalars }

  /// Prints everything; false when the output filled up, or the task was cancelled, first.
  mutating func run() -> Bool {
    var inString = false
    var escaped = false
    var index = 0
    while index < scalars.count {
      let scalar = scalars[index]
      index += 1
      if inString {
        guard write(scalar) else { return false }
        if escaped {
          escaped = false
        } else if scalar == "\\" {
          escaped = true
        } else if scalar == "\"" {
          inString = false
        }
        continue
      }
      let fits: Bool
      switch scalar {
      case "\"":
        inString = true
        fits = write(scalar)
      case "{", "[":
        let close: Unicode.Scalar = scalar == "{" ? "}" : "]"
        if nextSignificant(from: index) == close {
          // An empty object or array stays on its line.
          while index < scalars.count, scalars[index] != close { index += 1 }
          index += 1
          fits = write(scalar) && write(close)
        } else {
          depth += 1
          fits = write(scalar) && newline()
        }
      case "}", "]":
        depth = max(depth - 1, 0)
        fits = newline() && write(scalar)
      case ",":
        fits = write(scalar) && newline()
      case ":":
        fits = write(":") && write(" ")
      default:
        fits = Self.isSpace(scalar) || write(scalar)
      }
      guard fits else { return false }
    }
    return true
  }

  private mutating func write(_ scalar: Unicode.Scalar) -> Bool {
    guard written < TextFileContent.maximumPrettyBytes else { return false }
    out.append(scalar)
    written += scalar.utf8.count
    return true
  }

  private mutating func newline() -> Bool {
    guard lines < TextFileContent.maximumLines, write("\n") else { return false }
    lines += 1
    if lines % 1024 == 0, Task.isCancelled { return false }
    for _ in 0..<(depth * 2) {
      guard write(" ") else { return false }
    }
    return true
  }

  private func nextSignificant(from index: Int) -> Unicode.Scalar? {
    var next = index
    while next < scalars.count, Self.isSpace(scalars[next]) { next += 1 }
    return next < scalars.count ? scalars[next] : nil
  }

  private static func isSpace(_ scalar: Unicode.Scalar) -> Bool {
    scalar == " " || scalar == "\n" || scalar == "\r" || scalar == "\t"
  }
}
