import Foundation
import Observation

/// A project's Files page: its folders as far as they were opened, and a search over them.
@MainActor @Observable final class FilesModel {
  struct Results: Equatable {
    let words: String
    let groups: [FileMatchGroup]
    let cut: Bool
  }

  private(set) var tree = ProjectFileTree()
  private(set) var branch: String?
  /// Why the project's own folder couldn't be read; nil once it was.
  private(set) var failure: String?
  private(set) var results: Results?
  private(set) var searchFailure: String?
  var words = ""

  private let port: (any ProjectFilesGateway)?
  private let project: String

  init(port: (any ProjectFilesGateway)?, project: String) {
    self.port = port
    self.project = project
  }

  var searching: Bool { !asked.isEmpty }
  private var asked: String { words.trimmingCharacters(in: .whitespacesAndNewlines) }

  /// Reads the folders on screen again, all at once; what they held stays until they answer.
  func refresh() async {
    guard let port else {
      failure = WorkCopy.notOffered
      return
    }
    await withTaskGroup(of: Void.self) { group in
      for folder in tree.shown { group.addTask { await self.read(folder) } }
      group.addTask { await self.readBranch(from: port) }
    }
  }

  /// Opens or closes a folder at once; what one opened for the first time holds comes after.
  func toggle(_ folder: String) {
    if tree.toggle(folder) { Task { await read(folder) } }
  }

  /// Reads a folder from its start, or its next part.
  func read(_ folder: String, after: String? = nil) async {
    guard let port, tree.begin(folder) else { return }
    do {
      let page = try await port.files(in: project, at: folder, after: after)
      tree.took(page, of: folder, after: after)
      if folder.isEmpty { failure = nil }
    } catch {
      guard !Task.isCancelled else { return tree.dropped(folder) }
      let reason = FileCopy.reason(error)
      tree.failed(reason, of: folder)
      if folder.isEmpty, !tree.ready { failure = reason }
    }
  }

  private func readBranch(from port: any ProjectFilesGateway) async {
    if let repository = try? await port.repository(of: project) { branch = repository.branch }
  }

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
