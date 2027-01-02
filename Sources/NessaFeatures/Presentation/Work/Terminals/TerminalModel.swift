import Foundation
import Observation

/// One opened terminal: follows its output, keeps the reader's place in it, and sends what is
/// typed, in order.
@MainActor @Observable final class TerminalModel {
  enum Phase: Equatable {
    case opening, shown
    case failed(String)
  }

  private(set) var phase = Phase.opening
  private(set) var lines: [TerminalLine] = []
  private(set) var modes = TerminalModes()
  /// The line to keep in view where a program's screen is taller than the room for it.
  private(set) var workedLine: Int?
  private(set) var ended = false
  /// Whether there is a running terminal to type into.
  var takesInput: Bool { phase == .shown && !ended }
  private(set) var exitStatus: Int?
  private(set) var info: NessaTerminal?
  /// Set once the computer no longer has it.
  private(set) var gone = false
  private(set) var failure: String?
  /// Texts that didn't get through, oldest first, for the message box to take back.
  private(set) var returned: [String] = []
  /// Whether the reader is at the end. Read back, the lines hold still while more is written.
  var following = true { didSet { if following, !oldValue { publish() } } }

  let commands: TerminalCommands
  private let id: String
  private let port: (any TerminalsGateway)?
  @ObservationIgnored private var display = TerminalDisplay()
  @ObservationIgnored private var view: ShownTerminal?
  @ObservationIgnored private var viewID = UUID()
  @ObservationIgnored private var publishing: Task<Void, Never>?
  @ObservationIgnored private var publishedAt = ContinuousClock.now - .seconds(1)
  @ObservationIgnored private var writing: Task<Void, Never>?
  @ObservationIgnored private var sent:
    [(command: String, place: TerminalPlace, at: ContinuousClock.Instant)] = []
  @ObservationIgnored private var earlierWanted = false

  /// The screen is drawn at most this often, however fast a program writes.
  private static let frame = Duration.milliseconds(33)
  /// How long a command may take to be written out.
  private static let echoTime = Duration.seconds(5)

  init(id: String, port: (any TerminalsGateway)?, commands: TerminalCommands) {
    self.id = id
    self.port = port
    self.commands = commands
  }

  var text: String { display.text }

  /// Follows the terminal's name and state until cancelled.
  func watch() async {
    guard let port, let changes = try? await port.terminals() else { return }
    for await all in changes {
      info = all.first { $0.id == id }
      gone = info == nil
    }
  }

  /// Shows the terminal until cancelled or cut off.
  func follow(fit: TerminalFit) async {
    guard let port else {
      phase = .failed(WorkCopy.notOffered)
      return
    }
    var rest = Duration.seconds(1)
    while !Task.isCancelled {
      do {
        let shown = try await port.show(id, fit: fit)
        (view, viewID, display) = (shown, UUID(), TerminalDisplay())
        for try await message in shown.messages {
          rest = .seconds(1)
          display.take(message)
          read(earlier: earlierWanted)
          schedule()
        }
        return
      } catch {
        if Task.isCancelled { return }
        view = nil
        // What was shown stays readable while it is tried again.
        guard !lines.isEmpty, !(error is WorkRefusal) else {
          phase = .failed(Self.reason(error))
          return
        }
        try? await Task.sleep(for: rest)
        rest = min(rest * 2, .seconds(30))
      }
    }
  }

  func resize(to fit: TerminalFit) async {
    guard let view else { return }
    try? await view.fit(fit)
  }

  /// Reads the page before the oldest line shown.
  func readEarlier(_ wanted: Bool) {
    earlierWanted = wanted
    if wanted { read(earlier: true) }
  }

  private func read(earlier: Bool) {
    guard let view, let rows = display.nextRead(earlier: earlier) else { return }
    let current = viewID
    Task {
      do { try await view.read(rows) } catch {
        if viewID == current { display.readFailed() }
      }
    }
  }

  private func schedule() {
    guard publishing == nil else { return }
    let rest = Self.frame - (ContinuousClock.now - publishedAt)
    guard rest > .zero else {
      publish()
      return
    }
    publishing = Task {
      try? await Task.sleep(for: rest)
      publishing = nil
      publish()
    }
  }

  private func publish() {
    guard display.ready else { return }
    publishedAt = .now
    if following { display.letGo() }
    let newest = display.lines()
    let shown = following ? newest : lines.keepingPlace(in: newest)
    if shown != lines { lines = shown }
    if modes != display.modes { modes = display.modes }
    if workedLine != display.workedLine { workedLine = display.workedLine }
    if ended != display.ended { ended = display.ended }
    if exitStatus != display.exitStatus { exitStatus = display.exitStatus }
    if phase != .shown { phase = .shown }
    keepEchoed()
    if let first = commands.takeFirst(of: id) { run(first) }
  }

  private func keepEchoed() {
    guard !sent.isEmpty else { return }
    sent.removeAll { item in
      if display.wrote(item.command, at: item.place) {
        commands.history.ran(item.command)
        return true
      }
      return ContinuousClock.now - item.at > Self.echoTime
    }
  }

  /// Types `draft` and runs it.
  func run(_ draft: String) {
    let command = TerminalInput.straightened(draft).trimmingCharacters(in: .whitespacesAndNewlines)
    if !command.isEmpty { sent.append((command, display.typingPlace, .now)) }
    write(TerminalInput.text(draft, modes: modes) + TerminalInput.enter, from: draft)
  }

  /// Presses a key, after typing what is in the message box where the key works on it.
  func press(_ key: TerminalKey, after draft: String = "") {
    write(
      TerminalInput.text(draft, modes: modes) + TerminalInput.key(key, modes: modes), from: draft)
  }

  func control(_ letter: Character) {
    if let code = TerminalInput.control(letter) { write(code, from: "") }
  }

  private func write(_ text: String, from draft: String) {
    guard let port else { return }
    failure = nil
    following = true
    let before = writing
    writing = Task {
      await before?.value
      do { try await port.write(text, to: id) } catch {
        failure = "That didn’t reach your computer."
        if !draft.isEmpty { returned.append(draft) }
      }
    }
  }

  /// The next text to put back in the message box; none while something else is written there.
  func takeReturned(over draft: String) -> String? {
    draft.isEmpty && !returned.isEmpty ? returned.removeFirst() : nil
  }

  func rename(to title: String) {
    let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let port, !title.isEmpty, title != info?.title else { return }
    Task {
      do { try await port.rename(id, to: title) } catch { failure = "Couldn’t rename it." }
    }
  }

  func close() async -> Bool {
    guard let port else { return false }
    do {
      try await port.close(id)
      return true
    } catch {
      failure = "Couldn’t close it."
      return false
    }
  }

  private static func reason(_ error: any Error) -> String {
    ["terminal_not_found", "terminal_closing"].contains((error as? WorkRefusal)?.code)
      ? "This terminal is closed." : WorkCopy.reason(error)
  }
}

/// The commands run on one computer while the app is open, shared by its terminals. They stay in
/// memory: a command can hold a secret.
@MainActor @Observable final class TerminalCommands {
  var history = CommandHistory()
  @ObservationIgnored private var firsts: [String: String] = [:]

  /// Keeps what a new terminal is to run until it is shown, where a command that doesn't get
  /// through comes back.
  func runFirst(_ command: String, in terminal: String) { firsts[terminal] = command }
  func takeFirst(of terminal: String) -> String? { firsts.removeValue(forKey: terminal) }

  private static var held: [GatewayID: TerminalCommands] = [:]
  static func of(_ gateway: GatewayID) -> TerminalCommands {
    if let commands = held[gateway] { return commands }
    let commands = TerminalCommands()
    held[gateway] = commands
    return commands
  }
}
