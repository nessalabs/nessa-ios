import NessaDesignSystem
import Testing

@testable import NessaFeatures

@Test(arguments: [
  ("Ideas.txt", "text/plain", LibraryArtifact.Kind.text),
  ("main.swift", "text/plain", .code),
  ("panes.ts", "video/mp2t", .code),
  ("clip.mov", "video/quicktime", .video),
  ("notes.md", "application/octet-stream", .document),
  ("report.pdf", "", .pdf),
  ("budget.csv", "text/plain", .spreadsheet),
  ("package.json", "application/json", .data),
  ("sales.dashboard.json", "application/vnd.nessa.dashboard+json", .dashboard),
  ("photo.heic", "", .image),
  ("unknown", "", .other),
])
func aFileIsKnownByItsTypeAndWhereThatSaysLittleByItsName(
  name: String, mediaType: String, kind: LibraryArtifact.Kind
) {
  #expect(LibraryArtifact.Kind(fileName: name, mediaType: mediaType) == kind)
}

@Test func everyKindOfFileHasItsOwnDrawing() {
  #expect(
    LibraryArtifact.Kind.allCases.map { ArtifactCopy.glyph($0).rawValue }
      == LibraryArtifact.Kind.allCases.map(\.rawValue))
}
