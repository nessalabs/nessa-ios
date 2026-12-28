import Foundation

/// `projectFiles.*` on the live connection.
struct GatewayProjectFiles: ProjectFilesGateway {
  /// The most bytes one answer carries.
  static let partBytes = 32 * 1024
  let client: NessaGatewayClient

  func files(in project: String, at path: String, after: String?) async throws
    -> WorkPage<ProjectFile>
  {
    struct Params: Encodable {
      let projectId: String
      let path: String
      let after: String?
    }
    struct Answer: Decodable {
      struct Item: Decodable {
        let path: String
        let kind: String
        let size: Int?
        let change: String?
      }
      let items: [Item]
      let next: String?
    }
    let answer: Answer = try await client.workRequest(
      "projectFiles.list", params: Params(projectId: project, path: path, after: after))
    // A kind a newer computer adds is left out, not the whole folder.
    return WorkPage(
      items: answer.items.compactMap { item in
        ProjectFile.Kind(rawValue: item.kind).map {
          ProjectFile(
            path: item.path, kind: $0, size: item.size,
            change: item.change.map { ProjectFile.Change(rawValue: $0) ?? .modified })
        }
      }, next: answer.next)
  }

  /// As much of a search as the computer takes: it refuses more words or a longer text. Fewer
  /// words find more, so nothing that was looked for is lost.
  static func asked(_ words: String) -> String {
    let some = words.split(whereSeparator: \.isWhitespace).prefix(16).joined(separator: " ")
    return String(String.UnicodeScalarView(some.unicodeScalars.prefix(256)))
  }

  func search(_ words: String, in project: String) async throws -> (
    matches: [FileMatch], cut: Bool
  ) {
    struct Params: Encodable {
      let projectId: String
      let words: String
    }
    struct Answer: Decodable {
      struct Item: Decodable {
        let path: String
        let line: Int?
        let text: String?
      }
      let items: [Item]
      let truncated: Bool
    }
    let answer: Answer = try await client.workRequest(
      "projectFiles.search", params: Params(projectId: project, words: Self.asked(words)))
    return (
      answer.items.map { FileMatch(path: $0.path, line: $0.line, text: $0.text) }, answer.truncated
    )
  }

  func read(_ path: String, in project: String, from offset: Int) async throws -> ProjectFilePart {
    struct Params: Encodable {
      let projectId: String
      let path: String
      let offset: Int
      let maxBytes: Int
    }
    struct Answer: Decodable {
      let state: String
      let size: Int?
      let offset: Int?
      let data: Data?
      let version: String?
    }
    let answer: Answer = try await client.workRequest(
      "projectFiles.read",
      params: Params(projectId: project, path: path, offset: offset, maxBytes: Self.partBytes))
    switch answer.state {
    case "ready":
      guard let size = answer.size, answer.offset == offset else {
        throw NessaGatewayError.invalidFrame
      }
      return .bytes(answer.data ?? Data(), size: size, version: answer.version ?? "")
    case "binary": return .binary(size: answer.size ?? 0)
    case "missing": return .missing
    default: throw NessaGatewayError.invalidFrame
    }
  }

  func repository(of project: String) async throws -> ProjectRepository {
    struct Params: Encodable { let projectId: String }
    struct Answer: Decodable {
      let branch: String?
      let repository: GitHubRepository?
    }
    let answer: Answer = try await client.workRequest(
      "projectFiles.getBranch", params: Params(projectId: project))
    return ProjectRepository(branch: answer.branch, name: answer.repository)
  }
}
