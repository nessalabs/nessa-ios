import Foundation
import Observation

/// A search over the names and the text of a project's files.
@MainActor @Observable final class FileSearch {
  struct Results: Equatable {
    let words: String
    let groups: [FileMatchGroup]
    let cut: Bool
  }

  private(set) var results: Results?
  private(set) var searchFailure: String?
  var words = ""

  private let port: (any ProjectFilesGateway)?
  private let project: String

  init(port: (any ProjectFilesGateway)?, project: String) {
    self.port = port
    self.project = project
  }

  private var asked: String { words.trimmingCharacters(in: .whitespacesAndNewlines) }

  /// Searches for the words as they are now, once typing has paused. The last results stay
  /// until the new ones are here.
  func search() async {
    searchFailure = nil
    let asked = asked
    guard !asked.isEmpty else {
      results = nil
      return
    }
    guard results?.words != asked, let port else { return }
    do {
      try await Task.sleep(for: .milliseconds(200))
      let found = try await port.search(asked, in: project)
      guard !Task.isCancelled, asked == self.asked else { return }
      results = Results(
        words: asked, groups: FileMatchGroup.groups(found.matches), cut: found.cut)
    } catch {
      guard !Task.isCancelled, asked == self.asked else { return }
      results = nil
      searchFailure = FileCopy.reason(error)
    }
  }
}

enum FileCopy {
  static func reason(_ error: any Error) -> String {
    switch (error as? WorkRefusal)?.code {
    case "path_not_found", "not_a_folder": "This isn’t in the project any more."
    case "project_not_found": "This project isn’t on your computer any more."
    default: WorkCopy.reason(error)
    }
  }
}
