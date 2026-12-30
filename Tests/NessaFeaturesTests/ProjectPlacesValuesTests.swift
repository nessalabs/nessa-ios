import Testing

@testable import NessaFeatures

struct ProjectPlacesValuesTests {
  // MARK: - Files

  @Test func filesBreadcrumbsAndParentPath() {
    let root = FilesValues.breadcrumbs(for: "")
    #expect(root.map(\.name) == ["Files"])
    #expect(FilesValues.parentPath(of: "") == nil)

    let nested = FilesValues.breadcrumbs(for: "Sources/NessaDesignSystem/Tokens")
    #expect(nested.map(\.name) == ["Files", "Sources", "NessaDesignSystem", "Tokens"])
    #expect(nested.map(\.path) == [
      "",
      "Sources",
      "Sources/NessaDesignSystem",
      "Sources/NessaDesignSystem/Tokens",
    ])
    #expect(FilesValues.parentPath(of: "Sources/NessaDesignSystem/Tokens") == "Sources/NessaDesignSystem")
    #expect(FilesValues.parentPath(of: "Sources") == "")
  }

  @Test func filesSortPlacesFoldersFirstAlphabetically() {
    let unsorted = [
      ProjectFile(path: "zeta.swift", kind: .file),
      ProjectFile(path: "Sources", kind: .folder),
      ProjectFile(path: "Alpha.swift", kind: .file),
      ProjectFile(path: "docs", kind: .folder),
    ]
    let sorted = FilesValues.sortEntries(unsorted)
    #expect(sorted.map(\.name) == ["docs", "Sources", "Alpha.swift", "zeta.swift"])
  }
}
