import Foundation

/// Plain value representing one terminal row in ``TerminalsScreen``.
public struct TerminalRowValue: Identifiable, Equatable, Sendable {
  public let id: String
  public let title: String
  public let outcomeText: String
  public let ageText: String
  public let isRunning: Bool
  public let exitStatus: Int?

  public init(
    id: String,
    title: String,
    outcomeText: String,
    ageText: String,
    isRunning: Bool,
    exitStatus: Int? = nil
  ) {
    self.id = id
    self.title = title
    self.outcomeText = outcomeText
    self.ageText = ageText
    self.isRunning = isRunning
    self.exitStatus = exitStatus
  }

  /// Human-readable description of a terminal's current status or how it ended.
  public static func outcome(for terminal: NessaTerminal) -> String {
    if let status = terminal.status, !status.isEmpty {
      return status
    }
    if terminal.running {
      return "Running"
    }
    if let code = terminal.exitStatus {
      return code == 0 ? "Ended cleanly" : "Ended with code \(code)"
    }
    return "Finished"
  }
}

/// Plain values rendered by ``TerminalsScreen``.
public struct TerminalsScreenValues: Equatable, Sendable {
  public let running: [TerminalRowValue]
  public let finished: [TerminalRowValue]
  public let selectedTerminalID: String?
  public let isLoading: Bool
  public let errorMessage: String?
  public let canCreate: Bool

  public init(
    running: [TerminalRowValue] = [],
    finished: [TerminalRowValue] = [],
    selectedTerminalID: String? = nil,
    isLoading: Bool = false,
    errorMessage: String? = nil,
    canCreate: Bool = true
  ) {
    self.running = running
    self.finished = finished
    self.selectedTerminalID = selectedTerminalID
    self.isLoading = isLoading
    self.errorMessage = errorMessage
    self.canCreate = canCreate
  }

  public var isEmpty: Bool {
    running.isEmpty && finished.isEmpty
  }

  /// Groups a project's terminals into running and finished lists (newest first in each group).
  public static func build(
    from all: [NessaTerminal],
    projectID: String,
    projectChatIDs: Set<String> = [],
    selectedTerminalID: String? = nil,
    canCreate: Bool = true,
    now: Date = .now
  ) -> TerminalsScreenValues {
    let groups = TerminalGroups(all, of: projectID, chats: projectChatIDs)
    return TerminalsScreenValues(
      running: groups.running.map { terminal in
        TerminalRowValue(
          id: terminal.id,
          title: terminal.title,
          outcomeText: TerminalRowValue.outcome(for: terminal),
          ageText: RelativeAge.short(sinceMs: terminal.changedAtMs, now: now),
          isRunning: true,
          exitStatus: terminal.exitStatus
        )
      },
      finished: groups.finished.map { terminal in
        TerminalRowValue(
          id: terminal.id,
          title: terminal.title,
          outcomeText: TerminalRowValue.outcome(for: terminal),
          ageText: RelativeAge.short(sinceMs: terminal.changedAtMs, now: now),
          isRunning: false,
          exitStatus: terminal.exitStatus
        )
      },
      selectedTerminalID: selectedTerminalID,
      canCreate: canCreate
    )
  }
}

/// Pure command-history recorder enforcing Nessa's security invariant:
/// passwords and hidden/non-echoed terminal inputs are NEVER stored in command history.
public struct TerminalCommandRecorder: Equatable, Sendable {
  public private(set) var history: CommandHistory

  public init(history: CommandHistory = CommandHistory()) {
    self.history = history
  }

  /// Records a submitted line ONLY when it was visibly echoed by the terminal and not
  /// entered during hidden/password input.
  @discardableResult
  public mutating func recordIfSafe(
    _ rawInput: String,
    wasEchoed: Bool,
    isHiddenInput: Bool = false
  ) -> Bool {
    guard wasEchoed, !isHiddenInput else { return false }
    let normalized = TerminalInput.straightened(rawInput)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard !normalized.isEmpty, !normalized.contains(where: \.isNewline) else { return false }
    history.ran(normalized)
    return true
  }
}

/// Plain values rendered by ``TerminalSessionScreen``.
public struct TerminalSessionValues: Equatable, Sendable {
  public let id: String
  public let title: String
  public let statusText: String
  public let isRunning: Bool
  public let exitStatus: Int?
  public let outputLines: [String]
  public let recentCommands: [String]
  public let isConnected: Bool
  public let failureMessage: String?

  public init(
    id: String,
    title: String,
    statusText: String = "Running",
    isRunning: Bool = true,
    exitStatus: Int? = nil,
    outputLines: [String] = [],
    recentCommands: [String] = [],
    isConnected: Bool = true,
    failureMessage: String? = nil
  ) {
    self.id = id
    self.title = title
    self.statusText = statusText
    self.isRunning = isRunning
    self.exitStatus = exitStatus
    self.outputLines = outputLines
    self.recentCommands = recentCommands
    self.isConnected = isConnected
    self.failureMessage = failureMessage
  }
}

/// Plain values rendered by ``NewTerminalScreen``.
public struct NewTerminalValues: Equatable, Sendable {
  public let workingFolder: String
  public let isCreating: Bool
  public let errorMessage: String?

  public init(
    workingFolder: String,
    isCreating: Bool = false,
    errorMessage: String? = nil
  ) {
    self.workingFolder = workingFolder
    self.isCreating = isCreating
    self.errorMessage = errorMessage
  }
}
