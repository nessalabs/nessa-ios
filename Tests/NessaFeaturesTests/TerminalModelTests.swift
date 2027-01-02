import Foundation
import Testing

@testable import NessaFeatures

/// A terminal whose messages a test writes, and which keeps what is typed into it.
private actor Written: TerminalsGateway {
  let told: AsyncThrowingStream<TerminalMessage, any Error>.Continuation
  private let messages: AsyncThrowingStream<TerminalMessage, any Error>
  private(set) var typed: [String] = []
  private(set) var reads: [Range<Int>] = []
  private var refusing = false

  init() { (messages, told) = AsyncThrowingStream.makeStream() }
  func refuse(_ refusing: Bool) { self.refusing = refusing }
  func terminals() -> AsyncStream<[NessaTerminal]> { AsyncStream { $0.finish() } }
  func open(in project: String?) throws -> NessaTerminal { throw WorkRefusal(code: "unused") }
  func show(_ id: String, fit: TerminalFit) -> ShownTerminal {
    ShownTerminal(messages: messages, fit: { _ in }, read: { await self.note($0) })
  }
  func write(_ text: String, to id: String) async throws {
    // The first of two writes is the slower one.
    if typed.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
    if refusing { throw WorkRefusal(code: "terminal_not_found") }
    typed.append(text)
  }
  func rename(_ id: String, to title: String) {}
  func close(_ id: String) {}
  private func note(_ range: Range<Int>) { reads.append(range) }
}

private func frame(_ texts: [String], above: Int = 0) -> TerminalMessage {
  .frame(
    cursor: TerminalCursor(column: 0, row: 0, visible: false),
    rows: Dictionary(
      uniqueKeysWithValues: texts.enumerated().map { ($0, TerminalRow([TerminalRun($1)])) }),
    kept: TerminalKept(total: above + texts.count, above: above))
}

@MainActor private func until(_ what: () async -> Bool) async {
  for _ in 0..<400 where !(await what()) { try? await Task.sleep(for: .milliseconds(5)) }
}

@MainActor private func opened(
  first: String? = nil, refusing: Bool = false
) async -> (TerminalModel, Written, Task<Void, Never>) {
  let port = Written()
  await port.refuse(refusing)
  let commands = TerminalCommands()
  if let first { commands.runFirst(first, in: "t") }
  let model = TerminalModel(id: "t", port: port, commands: commands)
  let fit = TerminalFit(cols: 20, rows: 2)
  let following = Task { await model.follow(fit: fit) }
  port.told.yield(.ready(fit))
  port.told.yield(frame(["a", "b"]))
  await until { model.phase == .shown }
  return (model, port, following)
}

@MainActor @Test func aReaderWhoScrolledBackKeepsTheirLinesUntilTheyReturn() async {
  let (model, port, following) = await opened()
  #expect(model.lines.map(\.row.text) == ["a", "b"])
  model.following = false
  port.told.yield(frame(["b", "c"], above: 1))
  await until { await port.reads == [0..<1] }
  port.told.yield(
    .history(
      start: 0, rows: [TerminalRow([TerminalRun("a")])], kept: TerminalKept(total: 3, above: 1)))
  try? await Task.sleep(for: .milliseconds(80))
  #expect(model.lines.map(\.row.text) == ["a", "b"])
  model.following = true
  #expect(model.lines.map(\.row.text) == ["a", "b", "c"])
  following.cancel()
}

@MainActor @Test func whatIsTypedArrivesInOrder() async {
  let (model, port, following) = await opened()
  model.run("ls")
  model.press(.tab, after: "cd s")
  model.control("c")
  await until { await port.typed.count == 3 }
  #expect(await port.typed == ["ls\r", "cd s\t", "\u{3}"])
  following.cancel()
}

@MainActor @Test func aLineThatDidNotArriveComesBack() async {
  let (model, port, following) = await opened()
  await port.refuse(true)
  model.run("make")
  model.run("make test")
  await until { model.returned.count == 2 }
  #expect(model.takeReturned(over: "git st") == nil)
  #expect(model.takeReturned(over: "") == "make")
  #expect(model.takeReturned(over: "") == "make test")
  #expect(model.takeReturned(over: "") == nil)
  following.cancel()
}

@MainActor @Test func aNewTerminalRunsItsFirstCommandOnceShown() async {
  let (model, port, following) = await opened(first: "make")
  port.told.yield(frame(["a", "c"]))
  await until { model.lines.last?.row.text == "c" }
  await until { await !port.typed.isEmpty }
  #expect(await port.typed == ["make\r"])
  following.cancel()
}

@MainActor @Test func aFirstCommandThatDidNotArriveComesBack() async {
  let (model, _, following) = await opened(first: "make", refusing: true)
  await until { !model.returned.isEmpty }
  #expect(model.takeReturned(over: "") == "make")
  #expect(model.failure != nil)
  following.cancel()
}

@MainActor @Test func onlyWrittenOutCommandsAreOfferedAgain() async {
  let (model, port, following) = await opened()
  port.told.yield(frame(["", "Password?"]))
  await until { model.lines.last?.row.text == "Password?" }
  model.run("make test")
  model.run("Password?")
  port.told.yield(frame(["make test", "Password?"]))
  await until { !model.commands.history.commands.isEmpty }
  #expect(model.commands.history.commands == ["make test"])
  following.cancel()
}

@MainActor @Test func aTerminalThatIsGoneSaysSo() async {
  let port = SampleTerminals()
  let model = TerminalModel(id: "none", port: port, commands: TerminalCommands())
  await model.follow(fit: TerminalFit(cols: 80, rows: 24))
  #expect(model.phase == .failed("This terminal is closed."))
}

@MainActor @Test func onlyARunningTerminalThatIsShownTakesInput() async {
  let fresh = TerminalModel(id: "t", port: Written(), commands: TerminalCommands())
  #expect(!fresh.takesInput)
  let (model, port, following) = await opened()
  #expect(model.takesInput)
  port.told.yield(.ended(status: 0))
  await until { model.ended }
  #expect(model.ended && !model.takesInput)
  following.cancel()
}
