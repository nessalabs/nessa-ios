import Foundation

/// The words for one tool call, from what the agent reported of it.
enum StepWords {
  static func of(_ tool: NessaTool, running: Bool) -> String {
    let input = arguments(of: tool)
    func say(_ done: String, _ now: String, _ what: String) -> String {
      (running ? now : done) + " " + what
    }
    let path = path(of: tool, input: input)
    switch tool.kind {
    case "read":
      if let path { return say("Read", "Reading", name(path)) }
    case "edit":
      let files = Set((tool.changes ?? []).map(\.path)).count
      if files > 1 { return say("Edited", "Editing", "\(files) files") }
      if let path { return say("Edited", "Editing", name(path)) }
    case "delete":
      if let path { return say("Deleted", "Deleting", name(path)) }
    case "move":
      if let path { return say("Moved", "Moving", name(path)) }
    case "search":
      if let words = first(["pattern", "query", "q", "regex"], in: input) {
        return say("Searched for", "Searching for", line(words))
      }
    case "fetch":
      if let address = first(["url", "uri"], in: input), let host = URL(string: address)?.host() {
        return say("Opened", "Opening", host)
      }
      if let words = first(["query", "q"], in: input) {
        return say("Searched the web for", "Searching the web for", line(words))
      }
    case "execute":
      if let reason = reason(in: input) { return line(reason) }
      if let command = command(in: input) { return say("Ran", "Running", line(command)) }
    default:
      if let reason = reason(in: input), command(in: input) != nil { return line(reason) }
    }
    if let called = mcp(tool.title, tool.mcp) {
      return say("Used", "Using", "\(called.tool) in \(called.server)")
    }
    let title = line(tool.title.replacingOccurrences(of: "`", with: ""))
    if title.isEmpty { return running ? "Using a tool" : "Used a tool" }
    return title
  }

  static func path(of tool: NessaTool) -> String? {
    path(of: tool, input: tool.changes?.first == nil ? arguments(of: tool) : [:])
  }
  private static func path(of tool: NessaTool, input: [String: Any]) -> String? {
    tool.changes?.first?.path
      ?? first(["file_path", "path", "filePath", "notebook_path", "abs_path"], in: input)
  }
  static func name(_ path: String) -> String {
    String(path.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last ?? Substring(path))
  }

  /// A command's own explanation, where the agent gave one.
  static func reason(in input: [String: Any]) -> String? {
    first(["reason", "description", "justification"], in: input)
  }
  /// The script a shell call runs: its text, or the one handed to a shell (`bash -lc …`).
  static func command(in input: [String: Any]) -> String? {
    guard let value = input["command"] ?? input["cmd"] ?? input["script"] else { return nil }
    if let text = value as? String { return text.isEmpty ? nil : text }
    guard let words = value as? [String], !words.isEmpty else { return nil }
    if words.count == 3, ["-c", "-lc"].contains(words[1]),
      ["bash", "sh", "zsh", "dash", "fish"].contains(name(words[0]))
    {
      return words[2]
    }
    return words.map(quoted).joined(separator: " ")
  }
  private static func quoted(_ word: String) -> String {
    let plain = !word.isEmpty && word.allSatisfy { $0.isLetter || $0.isNumber || "-_./=:@%+,".contains($0) }
    return plain ? word : "'" + word.replacingOccurrences(of: "'", with: "'\\''") + "'"
  }

  /// The server and tool of an MCP call, as words. Agents that don't say so name them in the
  /// title, `mcp__server__tool`.
  static func mcp(_ title: String, _ named: NessaTool.MCP? = nil) -> (server: String, tool: String)? {
    if let named { return (spaced(named.server), spaced(named.tool)) }
    let parts = title.components(separatedBy: "__")
    guard parts.count >= 3, parts[0] == "mcp" else { return nil }
    return (spaced(parts[1]), spaced(parts[2...].joined(separator: " ")))
  }
  private static func spaced(_ name: String) -> String {
    name.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
  }

  static func arguments(of tool: NessaTool) -> [String: Any] {
    arguments(tool.mcp?.argumentsJson ?? tool.input)
  }
  /// One JSON object's members; the inner ones where an agent wraps them as
  /// `{server, tool, arguments}`.
  static func arguments(_ json: String) -> [String: Any] {
    guard let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
    else { return [:] }
    if object["server"] is String, object["tool"] is String,
      let inner = object["arguments"] as? [String: Any]
    {
      return inner
    }
    return object
  }
  static func first(_ keys: [String], in input: [String: Any]) -> String? {
    for key in keys {
      if let text = input[key] as? String, !text.allSatisfy(\.isWhitespace) {
        return text
      }
    }
    return nil
  }
  static func line(_ text: String) -> String {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let end = trimmed.firstIndex(where: \.isNewline) else { return trimmed }
    return String(trimmed[..<end]) + "…"
  }

  /// `text` without a terminal's escape sequences.
  static func plain(_ text: String) -> String {
    guard text.unicodeScalars.contains("\u{1B}") else { return text }
    return text.replacing(#/\x{1B}(?:\[[0-?]*[ -\/]*[@-~]|\][^\x{07}\x{1B}]*(?:\x{07}|\x{1B}\\)|[@-Z\\-_])/#, with: "")
  }

  /// `text` with the characters that reorder or hide what is around them spelled out, so what is
  /// approved is what is read.
  static func unmasked(_ text: String) -> String {
    guard text.unicodeScalars.contains(where: masks) else { return text }
    return text.unicodeScalars.reduce(into: "") { shown, scalar in
      if masks(scalar) {
        shown += "⟨U+" + String(scalar.value, radix: 16, uppercase: true) + "⟩"
      } else {
        shown.unicodeScalars.append(scalar)
      }
    }
  }
  private static func masks(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.value {
    case 0x09, 0x0A, 0x0D: false
    case 0x00...0x1F, 0x7F...0x9F, 0x061C, 0x200B, 0x200E, 0x200F, 0x2028...0x202E,
      0x2060...0x2069, 0xFEFF: true
    default: false
    }
  }
}
