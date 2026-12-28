import Foundation
import Synchronization
import Testing

@testable import NessaFeatures

private let version = String(repeating: "a", count: 64)
private let blob = String(repeating: "b", count: 40)

private final class Gateway: ChangesCalls {
  typealias Answer = @Sendable (String, [String: Any]) -> [String: Any]
  let answer: Answer
  let asked = Mutex<[String]>([])
  init(_ answer: @escaping Answer) { self.answer = answer }
  func ask<P: Encodable & Sendable, R: Decodable & Sendable>(_ method: String, _ params: P)
    async throws -> R
  {
    let sent = try JSONEncoder().encode(params)
    let words = try JSONSerialization.jsonObject(with: sent) as? [String: Any] ?? [:]
    asked.withLock { $0.append(String(decoding: sent, as: UTF8.self)) }
    let answered = try JSONSerialization.data(withJSONObject: answer(method, words))
    return try JSONDecoder().decode(R.self, from: answered)
  }
}

private func row(_ path: String, _ more: [String: Any] = [:]) -> [String: Any] {
  [
    "path": path, "oldPath": NSNull(), "status": "modified", "additions": 1, "deletions": 2,
    "binary": false, "oldBlob": blob, "newBlob": blob, "largeStamp": NSNull(),
  ].merging(more) { $1 }
}

private func page(_ rows: [[String: Any]], next: Int? = nil, version: String = version)
  -> [String: Any]
{
  var page: [String: Any] = [
    "state": "ready", "version": version, "root": "/r", "items": rows, "offset": 0,
    "repository": [
      "name": "nessa", "branch": "panes", "baseRef": "origin/main", "baseCommit": NSNull(),
    ], "totals": ["files": 2, "additions": 2, "deletions": 4], "truncated": false,
  ]
  page["next"] = next
  return page
}

@Test func theListIsReadPageByPageAtOneVersion() async throws {
  let gateway = Gateway { _, params in
    let asked = params["page"] as? [String: Any]
    if asked == nil { return page([row("a")], next: 1) }
    #expect(asked?["version"] as? String == version && asked?["offset"] as? Int == 1)
    return page([row("b", ["status": "added", "oldBlob": NSNull()])])
  }
  let list = try await GatewayChanges(calls: gateway).changes(in: "chat")
  #expect(list.files.map(\.path) == ["a", "b"])
  #expect(list.files[1].status == .added && list.files[1].oldBlob == nil)
  #expect(list.root == "/r" && list.branch == "panes" && list.base == "main")
  #expect(list.count == 2 && list.deletions == 4)
}

@Test func aListThatMovedBetweenPagesSaysSo() async throws {
  let other = String(repeating: "c", count: 64)
  let gateway = Gateway { _, params in
    params["page"] == nil ? page([row("a")], next: 1) : page([row("b")], version: other)
  }
  #expect(try await GatewayChanges(calls: gateway).changes(in: "chat").state == .moved)
  let elsewhere = Gateway { _, _ in ["state": "elsewhere"] }
  #expect(try await GatewayChanges(calls: elsewhere).changes(in: "chat").state == .elsewhere)
}

@Test func whatOriginsHeadPointsAtStaysUnnamed() {
  #expect(GatewayChanges.branchName("refs/remotes/origin/HEAD") == nil)
  #expect(GatewayChanges.branchName("refs/remotes/origin/main") == "main")
  #expect(GatewayChanges.branchName("feature/a") == "feature/a")
}

private func ranges(of text: Data) -> Gateway {
  Gateway { _, params in
    let offset = params["offset"] as? Int ?? 0
    let bytes = text.dropFirst(offset).prefix(params["maxBytes"] as? Int ?? 0)
    return [
      "state": "ready", "size": text.count, "offset": offset, "data": bytes.base64EncodedString(),
    ]
  }
}

@Test func aLargeSideIsJoinedFromItsRangesInOrder() async throws {
  let text = (0..<30_000).map { "é\($0)\n" }.joined()
  let gateway = ranges(of: Data(text.utf8))
  let file = ChangedFile(path: "a", status: .added, additions: 1, deletions: 0, newBlob: blob)
  let read = try await GatewayChanges(calls: gateway).contents(of: file, in: "c", version: version)
  #expect(read.old == .text(""))
  #expect(read.new == .text(text))
  #expect(gateway.asked.withLock { $0.allSatisfy { $0.contains(#""oldBlob":null"#) } })
}

@Test func aSideThatIsNotTextIsBinary() async throws {
  let file = ChangedFile(path: "a", status: .added, additions: 1, deletions: 0, newBlob: blob)
  let read = try await GatewayChanges(calls: ranges(of: Data([0xFF, 0xFE])))
    .contents(of: file, in: "c", version: version)
  #expect(read.new == .binary)
}

@Test func whatAReadSaysInsteadOfTextIsKept() async throws {
  let file = ChangedFile(
    path: "a", status: .modified, additions: 1, deletions: 0, oldBlob: blob, newBlob: blob)
  for (state, expected) in [
    ("tooLarge", ChangedFileText.tooLarge), ("missing", .missing), ("changed", .moved),
    ("moved", .moved), ("binary", .binary),
  ] {
    let gateway = Gateway { _, _ in ["state": state] }
    let read = try await GatewayChanges(calls: gateway).contents(of: file, in: "c", version: version)
    #expect(read.old == expected && read.new == expected)
  }
}

@Test func theGuideKeepsItsOrderLinesAndSmallerChanges() async throws {
  let gateway = Gateway { _, _ in
    [
      "root": "/r", "version": version,
      "guide": [
        "overview": [
          "title": "T", "summary": "S", "points": ["1", "2", "3"], "flow": [String: Any](),
        ],
        "parts": [
          [
            "title": "P", "body": "B",
            "files": [["path": "a", "lines": ["start": 2, "end": 5]], ["path": "b"]],
          ]
        ],
        "smaller": ["summary": "Rest", "groups": [Any](), "rest": ["label": "Other files"]],
      ],
    ]
  }
  let guide = try #require(try await GatewayChanges(calls: gateway).guide(in: "c"))
  #expect(guide.parts[0].files == [.init("a", lines: 2...5), .init("b")])
  #expect(guide.smaller?.rest == "Other files")
  #expect(guide.version == version && guide.points.count == 3)
  let none = Gateway { _, _ in ["root": "/r"] }
  #expect(try await GatewayChanges(calls: none).guide(in: "c") == nil)
}

private func object(_ json: String) -> [String: Any] {
  (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]
}

@Test func whatTheServerReallyAnswersIsRead() async throws {
  let gateway = Gateway { method, params in
    switch method {
    case "changes.list": return object(ServerChangesAnswers.list)
    case "changes.getGuide": return object(ServerChangesAnswers.guide)
    default:
      #expect(
        Set(params.keys) == [
          "sessionId", "version", "path", "side", "oldBlob", "newBlob", "offset", "maxBytes",
        ])
      let asked = "\(params["side"] ?? "") \(params["path"] ?? "")"
      let answer = object(ServerChangesAnswers.sides)[asked] as? [String: Any]
      #expect(answer != nil, "The server has no \(asked)")
      return answer ?? [:]
    }
  }
  let changes = GatewayChanges(calls: gateway)
  let list = try await changes.changes(in: "c")
  #expect(list.files.map(\.status) == [.modified, .added, .deleted, .added, .renamed, .added])
  #expect(list.files[4].oldPath == "old.txt" && list.files[1].binary)
  #expect(list.branch == "work" && list.base == "main" && list.repository == "repo")
  #expect(list.count == 6 && list.additions == 3 && list.deletions == 2 && !list.truncated)

  var read: [String: (old: ChangedFileText, new: ChangedFileText)] = [:]
  for file in list.files {
    read[file.path] = try await changes.contents(of: file, in: "c", version: #require(list.version))
  }
  #expect(read["a.txt"]?.old == .text("one\ntwo\n") && read["a.txt"]?.new == .text("one\nzwei\n"))
  #expect(read["gone.txt"]?.old == .text("bye\n") && read["gone.txt"]?.new == .text(""))
  #expect(read["new.txt"]?.old == .text("") && read["new.txt"]?.new == .text("hé\n"))
  #expect(read["bin.dat"]?.new == .binary && read["large.txt"]?.new == .tooLarge)

  let guide = try #require(try await changes.guide(in: "c"))
  #expect(guide.version == list.version && guide.root == list.root)
  #expect(guide.parts[0].files == [.init("new.txt"), .init("a.txt", lines: 1...2)])
  #expect(guide.smaller?.groups[0].files == [.init("moved.txt")])
  #expect(guide.smaller?.rest == "Other files")
  let without = Gateway { _, _ in object(ServerChangesAnswers.noGuide) }
  #expect(try await GatewayChanges(calls: without).guide(in: "c") == nil)
}

@Test func theSampleChangesCountWhatTheirTextsShow() async {
  let sample = SampleChanges()
  let list = await sample.changes(in: "c")
  for file in list.files {
    let read = await sample.contents(of: file, in: "c", version: "sample")
    guard case .text(let old) = read.old, case .text(let new) = read.new else {
      Issue.record("\(file.path) has no text")
      continue
    }
    let whole = LineDiff.whole(old: old, new: new)
    #expect(whole.filter { $0.kind == .added }.count == file.additions, "\(file.path)")
    #expect(whole.filter { $0.kind == .removed }.count == file.deletions, "\(file.path)")
  }
}
