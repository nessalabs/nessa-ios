import Foundation
import UniformTypeIdentifiers

extension LibraryArtifact.Kind {
  /// What a file in a chat is. A media type that says little (plain text for code, a video for
  /// TypeScript's ".ts", nothing for a linked path) leaves it to the name.
  init(fileName: String, mediaType: String) {
    let told = Self(mediaType: mediaType)
    guard [.text, .video, .other].contains(told) else {
      self = told
      return
    }
    let ending = (fileName as NSString).pathExtension.lowercased()
    switch TextFileKind.detect(name: fileName, mimeType: mediaType) {
    case .markdown: self = .document
    case .json: self = .data
    case .plain: self = .text
    case .source:
      switch ending {
      case "csv", "tsv": self = .spreadsheet
      case "html", "htm": self = .page
      case "xml", "yaml", "yml", "toml": self = .data
      default: self = .code
      }
    case nil:
      let named = UTType(filenameExtension: ending)?.preferredMIMEType.map(Self.init(mediaType:))
      self = told == .other ? named ?? .other : told
    }
  }
}
