import Foundation
import Testing

@testable import NessaFeatures

private func artifact(_ id: String) -> LibraryArtifact {
  LibraryArtifact(
    id: id, name: "\(id).md", kind: .document, mediaType: "text/markdown", size: 1, digest: id,
    recordedAtMs: 0)
}

/// Answers each page as it is told to, and holds one back until it is let go.
private actor PagedArtifacts: ArtifactsGateway {
  var pages: [String: Result<ArtifactPage, WorkRefusal>]
  private(set) var asked: [String] = []
  private var held: String?
  private var waiting: CheckedContinuation<Void, Never>?
  init(_ pages: [String: Result<ArtifactPage, WorkRefusal>]) { self.pages = pages }

  func set(_ key: String, _ page: Result<ArtifactPage, WorkRefusal>) { pages[key] = page }
  func hold(_ key: String) { held = key }
  func letGo() {
    held = nil
    waiting?.resume()
    waiting = nil
  }
  func isHolding() -> Bool { waiting != nil }

  func artifacts(in project: String, matching filter: ArtifactFilter, after: String?) async throws
    -> ArtifactPage
  {
    let key = (filter.query ?? "") + (after ?? "")
    asked.append(key)
    let page = pages[key] ?? .success(ArtifactPage(items: []))
    if held == key { await withCheckedContinuation { waiting = $0 } }
    return try page.get()
  }
  func versions(of id: String) -> [LibraryArtifact] { [] }
  func read(_ artifact: LibraryArtifact, into sink: @escaping @Sendable (Data) throws -> Void) {}
  func markOpened(_ id: String) {}
}

@MainActor private func ids(_ model: ArtifactsModel) -> [String]? { model.items.value?.map(\.id) }

@Test @MainActor func artifactPagesAddUpAndReadingAgainKeepsThem() async {
  let port = PagedArtifacts([
    "": .success(ArtifactPage(items: ["a", "b"].map(artifact), next: ">1", kinds: [.document])),
    ">1": .success(ArtifactPage(items: ["b", "c"].map(artifact))),
  ])
  let model = ArtifactsModel()
  await model.read(ArtifactFilter(), from: port, in: "p")
  await model.readMore(from: port, in: "p")
  #expect(ids(model) == ["a", "b", "c"])
  #expect(model.kinds == [.document])
  // The last page has none after it.
  await model.readMore(from: port, in: "p")
  #expect(await port.asked == ["", ">1"])

  // One more at the top: the rest stays where it was.
  await port.set("", .success(ArtifactPage(items: ["new", "a"].map(artifact), next: ">1")))
  await model.read(ArtifactFilter(), from: port, in: "p")
  #expect(ids(model) == ["new", "a", "b", "c"])
}

@Test @MainActor func anOvertakenAnswerIsDropped() async {
  let port = PagedArtifacts([
    "old": .success(ArtifactPage(items: [artifact("old")])),
    "new": .success(ArtifactPage(items: [artifact("new")])),
  ])
  await port.hold("old")
  let model = ArtifactsModel()
  let slow = Task { await model.read(ArtifactFilter(words: "old"), from: port, in: "p") }
  while await !port.isHolding() { await Task.yield() }
  await model.read(ArtifactFilter(words: "new"), from: port, in: "p")
  await port.letGo()
  await slow.value
  #expect(ids(model) == ["new"])
  #expect(model.filter.words == "new")
}

@Test @MainActor func aListSurvivesAFailedReadAndStartsAgainFromAPlaceThatIsGone() async {
  let port = PagedArtifacts([
    "": .success(ArtifactPage(items: [artifact("a")], next: ">1")),
    ">1": .failure(WorkRefusal(code: "unavailable")),
  ])
  let model = ArtifactsModel()
  await model.read(ArtifactFilter(), from: port, in: "p")
  await model.readMore(from: port, in: "p")
  #expect(model.stuck)
  #expect(ids(model) == ["a"])

  await port.set(">1", .failure(WorkRefusal(code: "invalid_request")))
  await port.set("", .success(ArtifactPage(items: [artifact("b")])))
  await model.readMore(from: port, in: "p")
  #expect(ids(model) == ["b"])

  await port.set("", .failure(WorkRefusal(code: "unavailable")))
  await model.read(ArtifactFilter(), from: port, in: "p")
  #expect(ids(model) == ["b"])
  // For other words there is nothing to keep.
  await port.set("x", .failure(WorkRefusal(code: "unavailable")))
  await model.read(ArtifactFilter(words: "x"), from: port, in: "p")
  #expect(ids(model) == nil)
}

@Test @MainActor func aListStartedOverFromAPlaceThatIsGoneReadsOnToItsEnd() async {
  let port = PagedArtifacts([
    "": .success(ArtifactPage(items: [artifact("a")], next: ">1")),
    ">1": .success(ArtifactPage(items: [artifact("b")], next: ">2")),
    ">2": .failure(WorkRefusal(code: "invalid_request")),
  ])
  let model = ArtifactsModel()
  await model.read(ArtifactFilter(), from: port, in: "p")
  await model.readMore(from: port, in: "p")
  let first = ArtifactPage(items: [artifact("a")], next: ">1")
  await port.set("", .failure(WorkRefusal(code: "unavailable")))
  await model.readMore(from: port, in: "p")
  #expect(ids(model) == ["a", "b"] && model.stuck)

  await port.set("", .success(first))
  await model.readMore(from: port, in: "p")
  #expect(ids(model) == ["a"] && !model.stuck)
  await port.set(">2", .success(ArtifactPage(items: [artifact("c")])))
  await model.readMore(from: port, in: "p")
  await model.readMore(from: port, in: "p")
  #expect(ids(model) == ["a", "b", "c"])
}

@Test func artifactFilterSendsOnlyWordsThatSaySomething() {
  #expect(ArtifactFilter(words: "  ").query == nil)
  #expect(ArtifactFilter(words: " plan ").query == "plan")
  #expect(ArtifactFilter(words: String(repeating: "a", count: 200)).query?.count == 128)
  #expect(!ArtifactFilter(sort: .recent).narrows)
}

@Test(arguments: [
  ("text/markdown; charset=utf-8", LibraryArtifact.Kind.document), ("text/html", .page),
  ("application/vnd.nessa.dashboard+json", .dashboard), ("text/csv", .spreadsheet),
  ("image/svg+xml", .image), ("video/mp4", .video), ("application/json", .data),
  ("application/octet-stream", .other),
])
func anArtifactsKindFollowsItsMediaType(_ mediaType: String, _ kind: LibraryArtifact.Kind) {
  #expect(LibraryArtifact.Kind(mediaType: mediaType) == kind)
}

@Test func artifactAnswersAreReadAsTheGatewaySendsThem() throws {
  let answer = try JSONDecoder().decode(
    ArtifactListDTO.self,
    from: Data(
      """
      {"items":[{"artifactId":"a1","name":"plan.md","title":null,"mediaType":"text/markdown",
      "kind":"hologram","size":4,"version":2,"digest":"sha256:00","recordedAtMs":5,
      "publisher":"agent","reach":"own","revision":9,"sessionId":"s1","sessionTitle":"Plans"}],
      "next":{"incarnation":"i","seq":3,"atMs":7},"whole":false,"kinds":["document","hologram"]}
      """.utf8))
  let item = try #require(answer.items.first?.artifact)
  #expect(item.title == "plan.md")
  #expect(item.kind == .other)
  #expect(item.chat == "s1")
  let versions = try JSONDecoder().decode(
    ArtifactVersionsDTO.self,
    from: Data(
      """
      {"artifactId":"a1","items":[{"artifactId":"a1","version":1,"source":{"kind":"agent"},
      "actor":{"kind":"agent","person":"p","surface":"s"},"recordedAtMs":4,"name":"plan.md",
      "digest":"sha256:00","mediaType":"text/markdown","size":4}],"more":false,"revision":9}
      """.utf8))
  #expect(versions.items.map(\.artifact.kind) == [.document])
  let token = try #require(try answer.next?.token())
  #expect(try ArtifactPlaceDTO(token: token) == ArtifactPlaceDTO(incarnation: "i", seq: 3, atMs: 7))
}

/// What the gateway's own tests are answered, word for word.
@Test func realArtifactAnswersAreRead() throws {
  let digest = "sha256:01ba4719c80b6fe911b091a7c05124b64eeece964e09c058ef8f9805daca546b"
  let answer = try JSONDecoder().decode(
    ArtifactListDTO.self,
    from: Data(
      """
      {"items":[{"artifactId":"87524950c6b09d1074194e59b808fcf5","name":"Plan.md",
      "mediaType":"text/markdown","kind":"document","size":1,"version":1,"digest":"\(digest)",
      "recordedAtMs":1700000000123,"publisher":"person","reach":"own","place":{},"revision":1}],
      "whole":true,"kinds":["document"],"plugins":[]}
      """.utf8))
  let item = try #require(answer.items.first?.artifact)
  #expect(item.id == "87524950c6b09d1074194e59b808fcf5")
  #expect(item.kind == .document)
  #expect(item.recordedAtMs == 1_700_000_000_123)
  #expect(item.chat == nil)
  #expect(answer.next == nil)
  let versions = try JSONDecoder().decode(
    ArtifactVersionsDTO.self,
    from: Data(
      """
      {"artifactId":"fc98188b92c8c76487516909806a04d0","items":[
      {"artifactId":"fc98188b92c8c76487516909806a04d0","version":1,"source":{"kind":"person"},
      "actor":{"kind":"person","person":"ann","surface":"credential-ann","personName":"Ann of org"},
      "recordedAtMs":1700000000123,"name":"Plan.md","digest":"\(digest)",
      "mediaType":"text/markdown","size":1}],"more":false,"revision":1}
      """.utf8))
  #expect(versions.items.map(\.artifact.digest) == [digest])
}

@Test func artifactAgesAreShortAndCountByTheCalendar() throws {
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
  calendar.locale = Locale(identifier: "en_US")
  let now = try #require(
    calendar.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 10)))
  func age(hours: Double) -> String {
    ArtifactCopy.age(
      (now.timeIntervalSince1970 - hours * 3600) * 1000, now: now, calendar: calendar)
  }
  #expect(age(hours: 0) == "now")
  #expect(age(hours: 0.1) == "6m ago")
  #expect(age(hours: 9) == "9h ago")
  #expect(age(hours: 11) == "Yesterday")
  #expect(age(hours: 60) == "Fri")
  #expect(age(hours: 24 * 8) == "Dec 20")
  #expect(age(hours: 24 * 400) == "Nov 23, 2025")
}

@Test func aPageRunsUnderTheRuleAndOpensOnlyLinksABrowserTakes() throws {
  let page = SandboxedPage.document(page: Data("<h1>Hi</h1>".utf8))
  let rule = try #require(page.range(of: "Content-Security-Policy"))
  let content = try #require(page.range(of: "<h1>"))
  #expect(rule.upperBound < content.lowerBound)
  #expect(page.contains("connect-src 'none'"))
  #expect(SandboxedPage.opens(try #require(URL(string: "https://example.com"))))
  #expect(!SandboxedPage.opens(try #require(URL(string: "javascript:alert(1)"))))
  #expect(!SandboxedPage.opens(try #require(URL(string: "file:///etc/hosts"))))
}
