import Foundation

actor SampleProjectFiles: ProjectFilesGateway {
  private static let folders: [String: [ProjectFile]] = [
    "": [
      ProjectFile(path: "docs", kind: .folder),
      ProjectFile(path: "src", kind: .folder, change: .modified),
      ProjectFile(path: "package.json", kind: .file, size: 1_840),
      ProjectFile(path: "README.md", kind: .file, size: 920),
    ],
    "docs": [ProjectFile(path: "docs/panes.md", kind: .file, size: 610)],
    "src": [
      ProjectFile(path: "src/pane-layout.ts", kind: .file, size: 480, change: .modified),
      ProjectFile(path: "src/pane-layout.test.ts", kind: .file, size: 1_020, change: .added),
    ],
  ]
  private static let text = """
    export const maxPanes = 4

    export function nextPane(count: number) {
      return Math.min(count + 1, maxPanes)
    }
    """

  func files(in project: String, at path: String, after: String?) throws -> WorkPage<ProjectFile> {
    guard let files = Self.folders[path] else { throw WorkRefusal(code: "path_not_found") }
    return WorkPage(items: files)
  }

  func search(_ words: String, in project: String) -> (matches: [FileMatch], cut: Bool) {
    let files = Self.folders.values.joined().filter { $0.kind == .file }.map(\.path).sorted()
    let named = files.filter { $0.localizedCaseInsensitiveContains(words) }.map {
      FileMatch(path: $0)
    }
    let inside = CodeLine.file(Self.text).filter {
      $0.text.localizedCaseInsensitiveContains(words)
    }.map { FileMatch(path: "src/pane-layout.ts", line: $0.new, text: $0.text) }
    return (named + inside, false)
  }

  func read(_ path: String, in project: String) -> ProjectFileText { .text(Self.text, cut: false) }
  func branch(of project: String) -> String? { "split-panes" }
}
