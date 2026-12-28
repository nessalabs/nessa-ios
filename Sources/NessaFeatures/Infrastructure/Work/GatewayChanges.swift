import Foundation

/// The calls the changes need, so the adapter can be tested without a connection.
protocol ChangesCalls: Sendable {
  func ask<P: Encodable & Sendable, R: Decodable & Sendable>(_ method: String, _ params: P)
    async throws -> R
}

/// `changes.*` of the gateway: the list in pages, each side of a file in ranges, and the guide.
struct GatewayChanges: ChangesGateway {
  let calls: any ChangesCalls
  static let rangeBytes = 32_768
  /// How many ranges of one side are on the way at once: a large file takes few round trips
  /// and still leaves the connection to the chat.
  static let rangesAtOnce = 3

  func changes(in chat: String) async throws -> ChangeList {
    let first: ListAnswer = try await calls.ask("changes.list", ListParams(sessionId: chat))
    guard first.state == .ready else { return ChangeList(state: first.state) }
    guard let version = first.version, let repository = first.repository, let totals = first.totals
    else { throw NessaGatewayError.invalidFrame }
    var files = try first.rows()
    var next = first.next
    while let offset = next {
      let page: ListAnswer = try await calls.ask(
        "changes.list", ListParams(sessionId: chat, page: .init(version: version, offset: offset)))
      guard page.state == .ready, page.version == version else { return ChangeList(state: .moved) }
      files += try page.rows()
      guard page.next.map({ $0 > offset }) ?? true else { throw NessaGatewayError.invalidFrame }
      next = page.next
    }
    return ChangeList(
      state: .ready, version: version, root: first.root, repository: repository.name,
      branch: repository.branch, base: repository.baseRef.flatMap(Self.branchName), files: files,
      count: totals.files, additions: totals.additions, deletions: totals.deletions,
      truncated: first.truncated ?? false)
  }

  /// "refs/remotes/origin/main" and "origin/main" are both main to a reader. What origin's
  /// HEAD points at is not said, so it stays unnamed.
  static func branchName(_ ref: String) -> String? {
    var name = Substring(ref)
    for lead in ["refs/remotes/", "refs/heads/", "origin/"] where name.hasPrefix(lead) {
      name = name.dropFirst(lead.count)
    }
    return name == "HEAD" ? nil : String(name)
  }

  func guide(in chat: String) async throws -> ChangeGuide? {
    let answer: GuideAnswer = try await calls.ask("changes.getGuide", ListParams(sessionId: chat))
    return answer.guide.map { $0.value(version: answer.version, root: answer.root) }
  }

  func contents(of file: ChangedFile, in chat: String, version: String) async throws
    -> (old: ChangedFileText, new: ChangedFileText)
  {
    guard !file.binary, file.status != .submodule else { return (.binary, .binary) }
    async let old = side("old", there: file.oldBlob != nil, of: file, in: chat, version: version)
    async let new = side(
      "new", there: file.newBlob != nil || file.largeStamp != nil, of: file, in: chat,
      version: version)
    return try await (old, new)
  }

  private func side(
    _ side: String, there: Bool, of file: ChangedFile, in chat: String, version: String
  ) async throws -> ChangedFileText {
    guard there else { return .text("") }
    @Sendable func range(_ offset: Int) async throws -> RangeAnswer {
      try await calls.ask(
        "changes.readFile",
        RangeParams(
          sessionId: chat, version: version, path: file.path, side: side, oldBlob: file.oldBlob,
          newBlob: file.newBlob, offset: offset, maxBytes: Self.rangeBytes))
    }
    let first = try await range(0)
    if let other = first.state.other { return other }
    var data = try first.bytes(at: 0)
    guard let size = first.size, data.count <= size else { throw NessaGatewayError.invalidFrame }
    let offsets = Array(stride(from: data.count, to: size, by: Self.rangeBytes))
    for start in stride(from: 0, to: offsets.count, by: Self.rangesAtOnce) {
      let batch = offsets[start..<min(start + Self.rangesAtOnce, offsets.count)]
      let answers = try await withThrowingTaskGroup(of: (Int, RangeAnswer).self) { group in
        for offset in batch { group.addTask { (offset, try await range(offset)) } }
        var answers: [Int: RangeAnswer] = [:]
        for try await (offset, answer) in group { answers[offset] = answer }
        return answers
      }
      for offset in batch {
        guard let answer = answers[offset] else { throw NessaGatewayError.invalidFrame }
        if let other = answer.state.other { return other }
        guard data.count == offset else { throw NessaGatewayError.invalidFrame }
        data += try answer.bytes(at: offset)
      }
    }
    guard data.count == size else { throw NessaGatewayError.invalidFrame }
    return String(data: data, encoding: .utf8).map(ChangedFileText.text) ?? .binary
  }
}

private struct ListParams: Encodable, Sendable {
  struct Page: Encodable, Sendable {
    let version: String
    let offset: Int
  }
  let sessionId: String
  var page: Page? = nil
}

private struct RangeParams: Encodable, Sendable {
  let sessionId: String
  let version: String
  let path: String
  let side: String
  let oldBlob: String?
  let newBlob: String?
  let offset: Int
  let maxBytes: Int

  enum CodingKeys: String, CodingKey {
    case sessionId, version, path, side, oldBlob, newBlob, offset, maxBytes
  }
  /// A side that isn't there is named as null, not left out.
  func encode(to encoder: any Encoder) throws {
    var values = encoder.container(keyedBy: CodingKeys.self)
    try values.encode(sessionId, forKey: .sessionId)
    try values.encode(version, forKey: .version)
    try values.encode(path, forKey: .path)
    try values.encode(side, forKey: .side)
    try values.encode(oldBlob, forKey: .oldBlob)
    try values.encode(newBlob, forKey: .newBlob)
    try values.encode(offset, forKey: .offset)
    try values.encode(maxBytes, forKey: .maxBytes)
  }
}

extension ChangeList.State: Decodable {}
extension ChangedFile.Status: Decodable {}

private struct ListAnswer: Decodable, Sendable {
  struct Repository: Decodable, Sendable {
    let name: String
    let branch: String?
    let baseRef: String?
  }
  struct Totals: Decodable, Sendable {
    let files: Int
    let additions: Int
    let deletions: Int
  }
  struct Row: Decodable, Sendable {
    let path: String
    let oldPath: String?
    let status: ChangedFile.Status
    let additions: Int
    let deletions: Int
    let binary: Bool
    let oldBlob: String?
    let newBlob: String?
    let largeStamp: String?
  }
  let state: ChangeList.State
  let version: String?
  let root: String?
  let repository: Repository?
  let items: [Row]?
  let next: Int?
  let totals: Totals?
  let truncated: Bool?

  func rows() throws -> [ChangedFile] {
    guard let items else { throw NessaGatewayError.invalidFrame }
    return items.map {
      ChangedFile(
        path: $0.path, oldPath: $0.oldPath, status: $0.status, additions: $0.additions,
        deletions: $0.deletions, binary: $0.binary, oldBlob: $0.oldBlob, newBlob: $0.newBlob,
        largeStamp: $0.largeStamp)
    }
  }
}

private struct RangeAnswer: Decodable, Sendable {
  enum State: String, Decodable, Sendable {
    case ready, binary, tooLarge, changed, missing, moved
    var other: ChangedFileText? {
      switch self {
      case .ready: nil
      case .binary: .binary
      case .tooLarge: .tooLarge
      case .missing: .missing
      case .changed, .moved: .moved
      }
    }
  }
  let state: State
  let size: Int?
  let offset: Int?
  let data: String?

  func bytes(at asked: Int) throws -> Data {
    guard offset == asked, let data, let bytes = Data(base64Encoded: data) else {
      throw NessaGatewayError.invalidFrame
    }
    return bytes
  }
}

private struct GuideAnswer: Decodable, Sendable {
  struct Lines: Decodable, Sendable {
    let start: Int
    let end: Int
  }
  struct File: Decodable, Sendable {
    let path: String
    let lines: Lines?
    var value: ChangeGuide.File {
      ChangeGuide.File(path, lines: lines.flatMap { $0.start <= $0.end ? $0.start...$0.end : nil })
    }
  }
  struct Overview: Decodable, Sendable {
    let title: String
    let summary: String
    let points: [String]
  }
  struct Part: Decodable, Sendable {
    let title: String
    let body: String
    let files: [File]
  }
  struct Group: Decodable, Sendable {
    let label: String
    let files: [File]
  }
  struct Rest: Decodable, Sendable { let label: String }
  struct Smaller: Decodable, Sendable {
    let summary: String
    let groups: [Group]
    let rest: Rest?
  }
  struct Guide: Decodable, Sendable {
    let overview: Overview
    let parts: [Part]
    let smaller: Smaller?

    func value(version: String?, root: String?) -> ChangeGuide {
      ChangeGuide(
        title: overview.title, summary: overview.summary, points: overview.points,
        parts: parts.enumerated().map {
          .init(
            id: $0.offset, title: $0.element.title, text: $0.element.body,
            files: $0.element.files.map(\.value))
        },
        smaller: smaller.map {
          .init(
            summary: $0.summary,
            groups: $0.groups.map { .init(title: $0.label, files: $0.files.map(\.value)) },
            rest: $0.rest?.label)
        }, version: version, root: root)
    }
  }
  let root: String?
  let guide: Guide?
  let version: String?
}

extension NessaGatewayClient: ChangesCalls {
  func ask<P: Encodable & Sendable, R: Decodable & Sendable>(_ method: String, _ params: P)
    async throws -> R
  { try await workRequest(method, params: params) }
}
