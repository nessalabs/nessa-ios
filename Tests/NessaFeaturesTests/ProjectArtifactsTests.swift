import Foundation
import Testing

@testable import NessaFeatures

private let now = Date(timeIntervalSince1970: 1_800_000_000)
private func ms(daysAgo: Double) -> Double { (now.timeIntervalSince1970 - daysAgo * 86_400) * 1000 }

private func chat(_ id: String, daysAgo: Double) -> NessaConversation {
  NessaConversation(
    conversationId: id, title: id, preview: nil, updatedAtMs: ms(daysAgo: daysAgo), running: false,
    channelId: "ch-1")
}

private func view(_ id: String, files: [[String]]) -> NessaConversationView {
  let turns = files.enumerated().map { index, names in
    var turn = NessaTurn(
      executionId: "\(id)-t\(index)", userText: "", status: "completed", error: nil, parts: [])
    turn.files = names.map { NessaFileAttachment(name: $0, mimeType: "application/octet-stream") }
    return turn
  }
  return NessaConversationView(
    conversationId: id, messages: turns, permissions: [], truncated: false,
    interactionViewError: nil, runtime: nil)
}

@Test func projectArtifactsAreNewestFirstAcrossChatsAndWithinOne() {
  let sources: [ProjectArtifacts.Source] = [
    .init(
      conversation: chat("old", daysAgo: 10), title: "Old chat",
      view: view("old", files: [["notes.md"]])),
    .init(
      conversation: chat("new", daysAgo: 1), title: "New chat",
      view: view("new", files: [["first.swift"], ["second.json", "third.png"]])),
    // A chat not read yet holds nothing to list.
    .init(conversation: chat("unread", daysAgo: 0), title: "Unread", view: nil),
  ]
  let artifacts = ProjectArtifacts.collect(sources)
  #expect(artifacts.map(\.title) == ["third.png", "second.json", "first.swift", "notes.md"])
  #expect(artifacts.map(\.chatTitle) == ["New chat", "New chat", "New chat", "Old chat"])
  #expect(Set(artifacts.map(\.id)).count == artifacts.count)
  #expect(artifacts.first?.conversationID == "new")
}

@Test func projectArtifactsGroupIntoThisWeekAndEarlier() {
  let sources: [ProjectArtifacts.Source] = [
    .init(conversation: chat("a", daysAgo: 2), title: "A", view: view("a", files: [["a.md"]])),
    .init(conversation: chat("b", daysAgo: 8), title: "B", view: view("b", files: [["b.md"]])),
  ]
  let sections = ProjectArtifacts.sections(ProjectArtifacts.collect(sources), now: now)
  #expect(sections.map(\.period) == [.thisWeek, .earlier])
  #expect(sections.map { $0.artifacts.map(\.title) } == [["a.md"], ["b.md"]])
  // A period with nothing in it is left out, and nothing at all makes no sections.
  #expect(ProjectArtifacts.sections(Array(ProjectArtifacts.collect(sources).prefix(1)), now: now)
    .map(\.period) == [.thisWeek])
  #expect(ProjectArtifacts.sections([], now: now).isEmpty)
}

@Test func artifactKindsComeFromTypeAndName() {
  #expect(ArtifactKind.of(name: "photo.bin", mimeType: "image/png") == .image)
  #expect(ArtifactKind.of(name: "Main.swift", mimeType: "text/plain") == .code)
  #expect(ArtifactKind.of(name: "rows.csv", mimeType: "text/csv") == .data)
  #expect(ArtifactKind.of(name: "Plan.md", mimeType: "text/markdown") == .document)
  #expect(ArtifactKind.of(name: "report", mimeType: "application/pdf") == .document)
  #expect(ArtifactKind.of(name: "archive.zip", mimeType: "application/zip") == .file)
  let image = NessaStoredAttachment(digest: "d", mimeType: "image/jpeg", size: 1)
  var turn = NessaTurn(executionId: "t", userText: "", status: "completed", error: nil, parts: [])
  turn.attachments = [image]
  let shown = NessaConversationView(
    conversationId: "c", messages: [turn], permissions: [], truncated: false,
    interactionViewError: nil, runtime: nil)
  let artifact = ProjectArtifacts.collect([
    .init(conversation: chat("c", daysAgo: 0), title: "C", view: shown)
  ]).first
  #expect(artifact?.kind == .image)
  #expect(artifact?.kind.title == "Image")
}

private actor Gauge {
  var inFlight = 0
  var peak = 0
  var done: [Int] = []
  func enter() {
    inFlight += 1
    peak = max(peak, inFlight)
  }
  func leave(_ item: Int) {
    inFlight -= 1
    done.append(item)
  }
}

@Test func readingAProjectsChatsKeepsFewInFlight() async {
  let gauge = Gauge()
  await BoundedConcurrency.forEach(Array(0..<20), limit: 4) { item in
    await gauge.enter()
    try? await Task.sleep(for: .milliseconds(5))
    await gauge.leave(item)
  }
  #expect(await gauge.peak <= 4)
  #expect(await gauge.peak >= 1)
  #expect(await gauge.done.sorted() == Array(0..<20))
}

@Test func theAgentSheetHasNoTabs() throws {
  // The sheet is the overview alone: no tab bar, no Artifacts tab.
  let source = try String(
    contentsOf: URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("Sources/NessaFeatures/Presentation/Pages/AgentDetailsView.swift"),
    encoding: .utf8)
  #expect(source.contains("AgentOverview("))
  #expect(!source.contains("Tabs("))
  #expect(!source.contains("SegmentedControl"))
  #expect(!source.contains("AgentArtifacts"))
  #expect(!source.contains(".artifacts"))
}
