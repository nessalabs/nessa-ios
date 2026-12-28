import Foundation
import NessaDesignSystem

/// How artifacts are named and drawn.
enum ArtifactCopy {
  static func name(_ kind: LibraryArtifact.Kind) -> String {
    switch kind {
    case .document: "Documents"
    case .page: "Pages"
    case .dashboard: "Dashboards"
    case .text: "Text"
    case .word: "Word"
    case .spreadsheet: "Spreadsheets"
    case .slides: "Slides"
    case .pdf: "PDF"
    case .image: "Images"
    case .video: "Videos"
    case .audio: "Audio"
    case .code: "Code"
    case .data: "Data"
    case .archive: "Archives"
    case .other: "Other files"
    }
  }
  static func name(_ sort: ArtifactSort) -> String {
    switch sort {
    case .newest: "Newest"
    case .recent: "Last opened"
    }
  }
  static func glyph(_ kind: LibraryArtifact.Kind) -> NessaFileGlyph.Kind {
    NessaFileGlyph.Kind(rawValue: kind.rawValue) ?? .other
  }
  static func art(_ kind: LibraryArtifact.Kind) -> ArtifactArt.Scene {
    switch kind {
    case .dashboard: .chart
    case .document, .text, .word, .pdf: .sheet
    case .page: .page
    case .image: .photo
    case .slides: .deck
    case .spreadsheet: .grid
    case .code, .data: .code
    case .video: .film
    case .audio: .sound
    case .archive, .other: .box
    }
  }

  /// "now", "5m ago", "2h ago", "Yesterday", "Tue", then "Dec 21", with the year once it isn't
  /// this one.
  static func age(
    _ atMs: Double, now: Date = .now, calendar: Calendar = .autoupdatingCurrent
  ) -> String {
    let date = Date(timeIntervalSince1970: atMs / 1000)
    let elapsed = max(0, now.timeIntervalSince(date))
    if elapsed < 60 { return "now" }
    if elapsed < 3600 { return "\(Int(elapsed / 60))m ago" }
    let days =
      calendar.dateComponents(
        [.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)
      ).day ?? 0
    if days < 1 || elapsed < 6 * 3600 { return "\(Int(elapsed / 3600))h ago" }
    if days == 1 { return "Yesterday" }
    var style = Date.FormatStyle(
      locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar,
      timeZone: calendar.timeZone)
    if days < 7 {
      style = style.weekday(.abbreviated)
    } else if calendar.isDate(date, equalTo: now, toGranularity: .year) {
      style = style.month(.abbreviated).day()
    } else {
      style = style.month(.abbreviated).day().year()
    }
    return date.formatted(style)
  }

  /// What a message about an artifact starts with, so its chat knows which one is meant.
  static func lead(_ artifact: LibraryArtifact) -> String {
    "About the artifact “\(artifact.title)”:"
  }
}
