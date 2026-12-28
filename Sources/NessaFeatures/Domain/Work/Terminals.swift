import Foundation

public struct NessaTerminal: Identifiable, Hashable, Sendable {
  public let id: String
  public let title: String
  /// Set for one started to run a command rather than a shell.
  public let command: Bool
  public let project: String?
  public let chat: String?
  public let folder: String
  public let runsOn: String
  public let startedAtMs: Double
  public let running: Bool
  public let exitStatus: Int?
  public let endedAtMs: Double?
  public init(
    id: String, title: String, command: Bool = false, project: String? = nil, chat: String? = nil,
    folder: String, runsOn: String, startedAtMs: Double, running: Bool = true,
    exitStatus: Int? = nil, endedAtMs: Double? = nil
  ) {
    self.id = id
    self.title = title
    self.command = command
    self.project = project
    self.chat = chat
    self.folder = folder
    self.runsOn = runsOn
    self.startedAtMs = startedAtMs
    self.running = running
    self.exitStatus = exitStatus
    self.endedAtMs = endedAtMs
  }
}

/// A stretch of a terminal's text: `start` is the first line's place in all `total` lines.
public struct TerminalText: Equatable, Sendable {
  public let start: Int
  public let lines: [String]
  public let total: Int
  public init(start: Int, lines: [String], total: Int) {
    self.start = start
    self.lines = lines
    self.total = total
  }
}

/// `terminals.*`. The phone reads a terminal's text and types into it; it never sizes it, so the
/// window on the computer keeps its shape.
public protocol TerminalsGateway: Sendable {
  func terminals() async throws -> [NessaTerminal]
  /// Yields whenever the list may have changed; ends with the connection.
  func changes() async -> AsyncStream<Void>
  func open(in project: String?, command: String?) async throws -> NessaTerminal
  /// `count` lines from `start`, or the last ones when nil.
  func text(of id: String, from start: Int?, count: Int) async throws -> TerminalText
  func write(_ data: String, to id: String) async throws
  func rename(_ id: String, to title: String) async throws
  func close(_ id: String) async throws
}
