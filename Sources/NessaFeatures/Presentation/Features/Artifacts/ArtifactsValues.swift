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

/// Plain values rendered by ``ArtifactDetailScreen``.
struct ArtifactDetailValue: Equatable, Sendable {
  let tile: ArtifactTileValue
  let mediaType: String
  let versionCount: Int
  let isExpanded: Bool

  var subtitle: String {
    let versionText = versionCount > 1 ? "v\(tile.version) of \(versionCount)" : "v\(tile.version)"
    return [tile.projectName, versionText, tile.age].filter { !$0.isEmpty }.joined(separator: " · ")
  }
}

/// Filter bucket shown in ``ArtifactsScreen``'s segmented control.
enum ArtifactKindBucket: String, CaseIterable, Hashable, Sendable {
  case all = "All"
  case docs = "Docs"
  case pages = "Pages"
  case images = "Images"
  case code = "Code"

  var title: String { rawValue }

  func matches(_ kind: LibraryArtifact.Kind) -> Bool {
    switch self {
    case .all:
      return true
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

  static func merge(
    _ sources: [SourceResult],
    selectedID: GatewayItemID? = nil,
    bucket: ArtifactKindBucket = .all,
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
      guard bucket.matches(artifact.kind) else { return nil }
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
