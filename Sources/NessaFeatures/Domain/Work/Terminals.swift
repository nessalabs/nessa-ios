import Foundation

public struct NessaTerminal: Identifiable, Hashable, Sendable {
  public let id: String
  public let title: String
  /// Set for one started to run a command rather than a shell.
  public let command: Bool
  public let project: String?
  public let chat: String?
  public let folder: String
  /// The other machine it runs on; nil on the computer itself.
  public let runsOn: String?
  public let startedAtMs: Double
  public let running: Bool
  public let exitStatus: Int?
  public let endedAtMs: Double?
  /// What its program says about itself, where it says anything.
  public let status: String?
  /// When it started, or when it ended.
  public var changedAtMs: Double { endedAtMs ?? startedAtMs }
  public init(
    id: String, title: String, command: Bool = false, project: String? = nil, chat: String? = nil,
    folder: String, runsOn: String? = nil, startedAtMs: Double, running: Bool = true,
    exitStatus: Int? = nil, endedAtMs: Double? = nil, status: String? = nil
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
    self.status = status
  }
}

/// How many characters fill a view of a terminal.
public struct TerminalFit: Hashable, Sendable {
  public let cols: Int
  public let rows: Int
  public init(cols: Int, rows: Int) {
    self.cols = cols
    self.rows = rows
  }
}

/// One terminal shown on this phone: what it says from now on, starting with its whole screen,
/// and the ways to ask it for more. Letting go of `messages` ends the view.
public struct ShownTerminal: Sendable {
  public let messages: AsyncThrowingStream<TerminalMessage, any Error>
  /// Tells how much fits here now. It sizes the terminal only while no window shows it.
  public let fit: @Sendable (TerminalFit) async throws -> Void
  /// Asks for kept rows, which come back as a `history` message.
  public let read: @Sendable (Range<Int>) async throws -> Void
  public init(
    messages: AsyncThrowingStream<TerminalMessage, any Error>,
    fit: @escaping @Sendable (TerminalFit) async throws -> Void,
    read: @escaping @Sendable (Range<Int>) async throws -> Void
  ) {
    self.messages = messages
    self.fit = fit
    self.read = read
  }
}

/// `terminals.*`. The phone shows a terminal as a view of its own and types into it. It never
/// takes the size from a window on the computer, which keeps its shape.
public protocol TerminalsGateway: Sendable {
  /// The person's terminals now, then all of them again on every change; ends with the
  /// connection.
  func terminals() async throws -> AsyncStream<[NessaTerminal]>
  func open(in project: String?) async throws -> NessaTerminal
  func show(_ id: String, fit: TerminalFit) async throws -> ShownTerminal
  func write(_ text: String, to id: String) async throws
  func rename(_ id: String, to title: String) async throws
  func close(_ id: String) async throws
}

/// One project's terminals as its page lists them, each group's newest first.
public struct TerminalGroups: Equatable, Sendable {
  public let running: [NessaTerminal]
  public let finished: [NessaTerminal]
  public var isEmpty: Bool { running.isEmpty && finished.isEmpty }

  /// `chats` are the project's: a command run from a chat counts as its project's.
  public init(_ all: [NessaTerminal], of project: String, chats: Set<String>) {
    let own = all.filter { terminal in
      terminal.project.map { $0 == project } ?? terminal.chat.map(chats.contains) ?? false
    }
    running = own.filter(\.running).sorted { ($0.startedAtMs, $0.id) > ($1.startedAtMs, $1.id) }
    finished = own.filter { !$0.running }
      .sorted { ($0.changedAtMs, $0.id) > ($1.changedAtMs, $1.id) }
  }
}
