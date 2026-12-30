import Foundation
import NessaDesignSystem

/// Plain value rendered by a single artifact tile in ``ArtifactsScreen``.
struct ArtifactTileValue: Identifiable, Hashable, Sendable {
  let id: GatewayItemID
  let artifactID: String
  let gateway: GatewayID
  let title: String
  let name: String
  let kind: LibraryArtifact.Kind
  let projectID: String?
  let projectName: String
  let age: String
  let recordedAtMs: Double
  let chatID: String?
  let version: Int
  let digest: String
  let sizeLabel: String
  let isSelected: Bool

  var icon: NessaIconName {
    kind.displayIcon
  }

  var kindLabel: String {
    kind.displayTitle
  }
}

/// The kinds of artifact the list can be narrowed to.
enum ArtifactKindBucket: String, CaseIterable, Hashable, Sendable {
  case docs = "Docs"
  case pages = "Pages"
  case images = "Images"
  case code = "Code"

  var title: String { rawValue }

  func matches(_ kind: LibraryArtifact.Kind) -> Bool {
    switch self {
    case .docs:
      return [.document, .text, .word, .pdf, .spreadsheet, .slides].contains(kind)
    case .pages:
      return [.page, .dashboard].contains(kind)
    case .images:
      return [.image, .video, .audio].contains(kind)
    case .code:
      return [.code, .data, .archive, .other].contains(kind)
    }
  }
}

/// What the list of artifacts is narrowed to; nil is everything.
struct ArtifactListFilter: Equatable, Sendable {
  /// An ``ArtifactKindBucket`` by its name.
  var kind: String?
  /// One of ``ArtifactsAggregator/projects(in:)``.
  var project: String?

  var bucket: ArtifactKindBucket? { kind.flatMap(ArtifactKindBucket.init(rawValue:)) }
  var isActive: Bool { kind != nil || project != nil }
}

/// Pure cross-project artifact aggregator: merges per-project and unprojected `artifacts.list`
/// responses, deduplicates by `(gateway, artifactID)`, filters, and sorts newest first.
enum ArtifactsAggregator {
  struct SourceResult: Sendable {
    let gateway: GatewayID
    /// `nil` for unprojected (`artifacts.list` with empty `projectId`).
    let projectID: String?
    let projectName: String
    let items: [LibraryArtifact]
  }

  /// The projects that made anything, by name, with what is in no project last.
  static func projects(in sources: [SourceResult]) -> [(id: String, title: String)] {
    sources.filter { !$0.items.isEmpty }
      .sorted {
        if ($0.projectID == nil) != ($1.projectID == nil) { return $1.projectID == nil }
        return $0.projectName.localizedCaseInsensitiveCompare($1.projectName) == .orderedAscending
      }
      .map { (projectKey($0.projectID, on: $0.gateway), $0.projectName) }
  }

  private static func projectKey(_ project: String?, on gateway: GatewayID) -> String {
    GatewayItemID(gateway: gateway, raw: project ?? NessaChannel.defaultID).token
  }

  static func merge(
    _ sources: [SourceResult],
    selectedID: GatewayItemID? = nil,
    filter: ArtifactListFilter = ArtifactListFilter(),
    query: String = "",
    formatAge: (Double) -> String = { ArtifactCopy.age($0) }
  ) -> [ArtifactTileValue] {
    var byID: [GatewayItemID: (artifact: LibraryArtifact, projectID: String?, projectName: String)] = [:]

    for source in sources {
      for artifact in source.items {
        let key = GatewayItemID(gateway: source.gateway, raw: artifact.id)
        if let existing = byID[key] {
          let preferNew: Bool
          if artifact.recordedAtMs != existing.artifact.recordedAtMs {
            preferNew = artifact.recordedAtMs > existing.artifact.recordedAtMs
          } else if artifact.version != existing.artifact.version {
            preferNew = artifact.version > existing.artifact.version
          } else {
            // Prefer a named project over unprojected when timestamps and versions tie.
            preferNew = existing.projectID == nil && source.projectID != nil
          }
          if preferNew {
            byID[key] = (artifact, source.projectID, source.projectName)
          }
        } else {
          byID[key] = (artifact, source.projectID, source.projectName)
        }
      }
    }

    let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

    return byID.compactMap { key, entry -> ArtifactTileValue? in
      let artifact = entry.artifact
      guard filter.bucket?.matches(artifact.kind) ?? true else { return nil }
      if let project = filter.project {
        guard project == projectKey(entry.projectID, on: key.gateway) else { return nil }
      }
      if !trimmedQuery.isEmpty {
        let matchesTitle = artifact.title.lowercased().contains(trimmedQuery)
        let matchesName = artifact.name.lowercased().contains(trimmedQuery)
        let matchesProject = entry.projectName.lowercased().contains(trimmedQuery)
        if !(matchesTitle || matchesName || matchesProject) { return nil }
      }
      return ArtifactTileValue(
        id: key,
        artifactID: artifact.id,
        gateway: key.gateway,
        title: artifact.title,
        name: artifact.name,
        kind: artifact.kind,
        projectID: entry.projectID,
        projectName: entry.projectName,
        age: formatAge(artifact.recordedAtMs),
        recordedAtMs: artifact.recordedAtMs,
        chatID: artifact.chat,
        version: artifact.version,
        digest: artifact.digest,
        sizeLabel: Self.formatByteSize(artifact.size),
        isSelected: key == selectedID
      )
    }
    .sorted { lhs, rhs in
      if lhs.recordedAtMs != rhs.recordedAtMs {
        return lhs.recordedAtMs > rhs.recordedAtMs
      }
      return lhs.artifactID < rhs.artifactID
    }
  }

  static func formatByteSize(_ bytes: Int) -> String {
    guard bytes > 0 else { return "0 B" }
    if bytes < 1024 { return "\(bytes) B" }
    let kb = Double(bytes) / 1024.0
    if kb < 1024 { return String(format: "%.1f KB", kb) }
    let mb = kb / 1024.0
    return String(format: "%.1f MB", mb)
  }
}

extension LibraryArtifact.Kind {
  var displayTitle: String {
    switch self {
    case .document: "Document"
    case .page: "Page"
    case .dashboard: "Dashboard"
    case .text: "Text"
    case .word: "Word"
    case .spreadsheet: "Sheet"
    case .slides: "Slides"
    case .pdf: "PDF"
    case .image: "Image"
    case .video: "Video"
    case .audio: "Audio"
    case .code: "Code"
    case .data: "Data"
    case .archive: "Archive"
    case .other: "File"
    }
  }

  var displayIcon: NessaIconName {
    switch self {
    case .page, .dashboard: .site
    case .code, .data: .diff
    case .document, .text, .word, .spreadsheet, .slides, .pdf: .file
    case .image, .video, .audio, .archive, .other: .artifact
    }
  }
}
