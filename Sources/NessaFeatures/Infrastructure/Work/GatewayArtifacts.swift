import Foundation

/// `artifacts.*` of one connection. The vendored wire contract predates most of these calls, so
/// their answers are checked here as they decode.
struct GatewayArtifacts: ArtifactsGateway {
  let client: NessaGatewayClient
  /// More than a phone shows at once, and well inside one answer's size.
  private static let pageLimit = 60

  func artifacts(in project: String, matching filter: ArtifactFilter, after: String?) async throws
    -> ArtifactPage
  {
    let answer: ArtifactListDTO = try await client.workRequest(
      "artifacts.list",
      params: ArtifactListAsk(
        sort: filter.sort.rawValue, limit: Self.pageLimit, projectId: project,
        kind: filter.kind?.rawValue, query: filter.query,
        after: try after.map(ArtifactPlaceDTO.init(token:))))
    return ArtifactPage(
      items: answer.items.map(\.artifact), next: try answer.next?.token(),
      kinds: answer.kinds?.compactMap(LibraryArtifact.Kind.init(rawValue:)))
  }

  /// O(versions), of which there are at most 200.
  func versions(of id: String) async throws -> [LibraryArtifact] {
    struct Ask: Encodable, Sendable {
      let artifactId: String
      var after: Int?
    }
    var ask = Ask(artifactId: id)
    var versions: [LibraryArtifact] = []
    while true {
      let page: ArtifactVersionsDTO = try await client.workRequest(
        "artifacts.listVersions", params: ask)
      guard page.artifactId == id, let last = page.items.last,
        last.version > versions.last?.version ?? 0
      else {
        if !page.more, !versions.isEmpty { return versions.reversed() }
        throw NessaGatewayError.invalidFrame
      }
      versions += page.items.map(\.artifact)
      guard page.more else { return versions.reversed() }
      ask.after = last.version
    }
  }

  func read(_ artifact: LibraryArtifact, into sink: @escaping @Sendable (Data) throws -> Void)
    async throws
  {
    try await client.readHeldFile(
      NessaUploadedFile(
        digest: artifact.digest, mimeType: artifact.mediaType, size: artifact.size,
        name: artifact.name),
      heldBy: .artifact(artifact.id), into: sink)
  }

  func markOpened(_ id: String) async throws {
    struct Ask: Encodable, Sendable { let artifactId: String }
    let _: Ignored = try await client.workRequest(
      "artifacts.markOpened", params: Ask(artifactId: id))
  }
  private struct Ignored: Decodable, Sendable {}
}

struct ArtifactListAsk: Encodable, Sendable {
  let sort: String
  let limit: Int
  let projectId: String
  let kind: String?
  let query: String?
  let after: ArtifactPlaceDTO?
}

/// Where a listing goes on. The port carries it as one opaque word.
struct ArtifactPlaceDTO: Codable, Sendable, Equatable {
  let incarnation: String
  let seq: Int
  let atMs: Int?

  init(incarnation: String, seq: Int, atMs: Int? = nil) {
    self.incarnation = incarnation
    self.seq = seq
    self.atMs = atMs
  }
  init(token: String) throws {
    self = try JSONDecoder().decode(Self.self, from: Data(token.utf8))
  }
  func token() throws -> String { String(decoding: try JSONEncoder().encode(self), as: UTF8.self) }
}

struct ArtifactListDTO: Decodable, Sendable {
  struct Row: Decodable, Sendable {
    let artifactId: String
    let name: String
    let title: String?
    let mediaType: String
    let kind: String
    let size: Int
    let version: Int
    let digest: String
    let recordedAtMs: Double
    let sessionId: String?
    let sessionTitle: String?

    var artifact: LibraryArtifact {
      LibraryArtifact(
        id: artifactId, name: name, title: title,
        // A kind a newer gateway names is still a file.
        kind: LibraryArtifact.Kind(rawValue: kind) ?? .other, mediaType: mediaType, size: size,
        version: version, digest: digest, chat: sessionId, chatTitle: sessionTitle,
        recordedAtMs: recordedAtMs)
    }
  }
  let items: [Row]
  let next: ArtifactPlaceDTO?
  let kinds: [String]?
}

struct ArtifactVersionsDTO: Decodable, Sendable {
  struct Version: Decodable, Sendable {
    let artifactId: String
    let name: String
    let title: String?
    let mediaType: String
    let size: Int
    let version: Int
    let digest: String
    let recordedAtMs: Double

    var artifact: LibraryArtifact {
      LibraryArtifact(
        id: artifactId, name: name, title: title, kind: .init(mediaType: mediaType, name: name),
        mediaType: mediaType, size: size, version: version, digest: digest,
        recordedAtMs: recordedAtMs)
    }
  }
  let artifactId: String
  let items: [Version]
  let more: Bool
}
