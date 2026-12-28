import Foundation

actor SampleArtifacts: ArtifactsGateway {
  private static func library() -> [LibraryArtifact] {
    [
      LibraryArtifact(
        id: "art-1", title: "Open and closed issues", kind: .dashboard, mediaType: "text/html",
        size: 2_400, version: 3, digest: "d1", chatTitle: "Dashboard of issues",
        recordedAtMs: sampleTime(minutesAgo: 1)),
      LibraryArtifact(
        id: "art-2", title: "Pane rules", kind: .document, mediaType: "text/markdown", size: 640,
        digest: "d2", chatTitle: "Split panes", recordedAtMs: sampleTime(minutesAgo: 40)),
    ]
  }

  func artifacts(
    in project: String, kind: LibraryArtifact.Kind?, sort: ArtifactSort, after: String?
  ) -> WorkPage<LibraryArtifact> {
    WorkPage(items: Self.library().filter { kind == nil || $0.kind == kind })
  }
  func artifact(_ id: String) throws -> LibraryArtifact {
    guard let found = Self.library().first(where: { $0.id == id }) else {
      throw WorkRefusal(code: "artifact_not_found")
    }
    return found
  }
  func versions(of id: String) throws -> [LibraryArtifact] { [try artifact(id)] }
  func bytes(of artifact: LibraryArtifact) -> Data {
    let text =
      artifact.mediaType == "text/html"
      ? "<html><body style=\"font:17px -apple-system;background:#0a0a0a;color:#fafafa\"><h1>38 open</h1></body></html>"
      : "# Pane rules\n\nFour panes at most."
    return Data(text.utf8)
  }
  func markOpened(_ id: String) {}
}
