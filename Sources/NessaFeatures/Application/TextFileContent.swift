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
    "gitignore", "dockerignore", "editorconfig", "lock", "mk", "cmake", "bat", "ps1", "vim",
  ]
  /// Files known by their whole name rather than an extension.
  private static let sourceNames: Set<String> = [
    "makefile", "dockerfile", "gemfile", "podfile", "rakefile", "procfile", "brewfile", "justfile",
    "license", "readme",
  ]
  private static let sourceMIMETypes: Set<String> = [
    "application/javascript", "application/x-javascript", "application/typescript",
    "application/xml", "application/x-yaml", "application/yaml", "application/toml",
    "application/x-sh", "application/sql", "application/graphql", "application/x-httpd-php",
  ]

  /// The viewer a file opens in, by its extension first and its MIME type after; nil for a file
  /// Quick Look shows better (PDF, pictures, Office, rich text, and anything unknown).
  static func detect(name: String, mimeType: String) -> TextFileKind? {
    let ext = (name as NSString).pathExtension.lowercased()
    if markdownExtensions.contains(ext) { return .markdown }
    if plainExtensions.contains(ext) { return .plain }
    if jsonExtensions.contains(ext) { return .json }
    if sourceExtensions.contains(ext) { return .source }
    if ext.isEmpty, sourceNames.contains(name.lowercased()) { return .source }

    let mime = mimeType.lowercased().split(separator: ";").first.map {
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

/// A text file read for the viewer, bounded so a multi-megabyte log neither stalls reading nor
/// drawing: at most `maximumBytes` are read, at most `maximumLines` lines kept, and a line
/// longer than `maximumLineLength` is broken into pieces.
struct TextFileContent: Equatable, Sendable {
  static let maximumBytes = 2 * 1024 * 1024
  static let maximumLines = 5_000
  static let maximumLineLength = 2_000

  /// Why only part of a file is shown.
  enum Truncation: Equatable, Sendable {
    /// The first this many lines.
    case lines(Int)
    /// The first this many bytes.
    case bytes(Int)
  }

  /// The whole text shown, for markdown; the lines' text joined, for the rest.
  let text: String
  /// The text's lines, for a file shown line by line; empty for markdown.
  let lines: [String]
  let truncation: Truncation?

  /// Reads the start of the file at `url` for a viewer of `kind`.
  static func read(_ url: URL, as kind: TextFileKind) throws -> TextFileContent {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    let data = try handle.read(upToCount: maximumBytes + 1) ?? Data()
    return make(data, as: kind)
  }

  /// The content a viewer of `kind` shows for a file starting with `data`; more than
  /// `maximumBytes` means the file goes on.
  static func make(_ data: Data, as kind: TextFileKind) -> TextFileContent {
    let cut = data.count > maximumBytes
    var text = decode(cut ? data.prefix(maximumBytes) : data, cut: cut)
    if cut, let lastBreak = text.lastIndex(of: "\n") {
      // A partial last line would read as if the file ended mid-sentence.
      text = String(text[..<lastBreak])
    }
    if kind == .json, !cut, let pretty = prettyJSON(text) { text = pretty }
    if kind == .markdown {
      return TextFileContent(text: text, lines: [], truncation: cut ? .bytes(maximumBytes) : nil)
    }
    var lines: [String] = []
    var truncation: Truncation? = cut ? .bytes(maximumBytes) : nil
    // A final line break ends the last line rather than starting an empty one.
    let body = text.last?.isNewline == true ? text.dropLast() : Substring(text)
    // Empty lines kept; CRLF is one character, so one break. An empty file has no lines.
    for line in body.isEmpty ? [] : body.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
      if lines.count >= maximumLines {
        truncation = .lines(maximumLines)
        break
      }
      var rest = Substring(line)
      repeat {
        let piece = rest.prefix(maximumLineLength)
        lines.append(String(piece))
        rest = rest.dropFirst(piece.count)
      } while !rest.isEmpty && lines.count < maximumLines
      if !rest.isEmpty { truncation = .lines(maximumLines); break }
    }
    return TextFileContent(text: text, lines: lines, truncation: truncation)
  }

  /// UTF-8, dropping a character cut off at the end when the read stopped partway; bytes that
  /// aren't UTF-8 at all come through as replacement characters, so nothing fails to show.
  private static func decode(_ data: Data, cut: Bool) -> String {
    var data = data
    for _ in 0...(cut ? 3 : 0) {
      if let text = String(data: data, encoding: .utf8) { return text }
      guard cut, !data.isEmpty else { break }
      data.removeLast()
    }
    return String(decoding: data, as: UTF8.self)
  }

  /// `text` indented two spaces a level, keys kept in their order and numbers as written; nil
  /// when it isn't JSON.
  static func prettyJSON(_ text: String) -> String? {
    guard let data = text.data(using: .utf8),
      (try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)) != nil
    else { return nil }
    let scalars = Array(text.unicodeScalars)
    var out = String.UnicodeScalarView()
    var depth = 0
    var inString = false
    var escaped = false
    func newline() {
      out.append("\n")
      out.append(contentsOf: String(repeating: "  ", count: depth).unicodeScalars)
    }
    func nextSignificant(after index: Int) -> Unicode.Scalar? {
      var next = index + 1
      while next < scalars.count, Self.isJSONSpace(scalars[next]) { next += 1 }
      return next < scalars.count ? scalars[next] : nil
    }
    var index = 0
    while index < scalars.count {
      let scalar = scalars[index]
      defer { index += 1 }
      if inString {
        out.append(scalar)
        if escaped {
          escaped = false
        } else if scalar == "\\" {
          escaped = true
        } else if scalar == "\"" {
          inString = false
        }
        continue
      }
      switch scalar {
      case "\"":
        inString = true
        out.append(scalar)
      case "{", "[":
        out.append(scalar)
        let close: Unicode.Scalar = scalar == "{" ? "}" : "]"
        if nextSignificant(after: index) == close {
          // An empty object or array stays on its line.
          while index + 1 < scalars.count, scalars[index + 1] != close { index += 1 }
          index += 1
          out.append(close)
        } else {
          depth += 1
          newline()
        }
      case "}", "]":
        depth = max(depth - 1, 0)
        newline()
        out.append(scalar)
      case ",":
        out.append(scalar)
        newline()
      case ":":
        out.append(contentsOf: ": ".unicodeScalars)
      default:
        if !isJSONSpace(scalar) { out.append(scalar) }
      }
    }
    return String(out)
  }

  private static func isJSONSpace(_ scalar: Unicode.Scalar) -> Bool {
    scalar == " " || scalar == "\n" || scalar == "\r" || scalar == "\t"
  }
}
