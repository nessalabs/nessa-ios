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
