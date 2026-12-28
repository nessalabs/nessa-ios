import Foundation

actor SampleProjectFiles: ProjectFilesGateway {
  private static let model = "src/desktop/workspace/model"
  private static let layout = """
    /** Panes hold fractions of the chat area, never pixels. */
    export const MAX_PANES = 4

    export function fractionsFor(panes: readonly string[]): number[] {
      const shown = Math.min(panes.length, MAX_PANES)
      return Array.from({ length: shown }, () => 1 / shown)
    }

    export function dropInto(panes: string[], target: string, chat: string): string[] {
      if (panes.length < MAX_PANES) {
        const at = panes.indexOf(target) + 1
        return [...panes.slice(0, at), chat, ...panes.slice(at)]
      }
      return panes.map((id) => (id === target ? chat : id))
    }

    """
  private static let agents = """
    # Working in this project

    Read the **standards** before changing anything.

    ## Checks

    - [x] Unit tests
    - [ ] Desktop stories

    Run them with `pnpm test`.

    """
  private static let folders: [String: [ProjectFile]] = [
    "": [
      folder("crates"), folder("docs"), folder("src", changed: true), file("AGENTS.md"),
      file("logo.png"), file("package.json"),
    ],
    "crates": [folder("crates/gateway"), folder("crates/server")],
    "crates/gateway": [file("crates/gateway/Cargo.toml")],
    "crates/server": [],
    "docs": [file("docs/panes.md")],
    "src": [folder("src/desktop", changed: true), folder("src/shared")],
    "src/shared": [file("src/shared/index.ts")],
    "src/desktop": [folder("src/desktop/workspace", changed: true)],
    "src/desktop/workspace": [
      folder(model, changed: true), folder("src/desktop/workspace/ui"),
    ],
    "src/desktop/workspace/ui": [file("src/desktop/workspace/ui/split-panes.tsx")],
    model: [
      file("\(model)/drop-target.ts", .added), file("\(model)/focus.ts", .modified),
      file("\(model)/index.ts", .modified), file("\(model)/old-layout.ts", .deleted),
      file("\(model)/pane-layout.ts", .added),
    ],
  ]
  private static func folder(_ path: String, changed: Bool = false) -> ProjectFile {
    ProjectFile(path: path, kind: .folder, change: changed ? .modified : nil)
  }
  private static func file(_ path: String, _ change: ProjectFile.Change? = nil) -> ProjectFile {
    ProjectFile(path: path, kind: .file, size: 1_024, change: change)
  }
  private static func text(of path: String) -> String {
    path.hasSuffix(".md") ? agents : layout
  }

  func files(in project: String, at path: String, after: String?) throws -> WorkPage<ProjectFile> {
    guard let files = Self.folders[path] else { throw WorkRefusal(code: "path_not_found") }
    return WorkPage(items: files)
  }

  func search(_ words: String, in project: String) -> (matches: [FileMatch], cut: Bool) {
    let files = Self.folders.values.joined().filter { $0.kind == .file }.map(\.path).sorted()
    let named = files.filter { $0.localizedCaseInsensitiveContains(words) }.map {
      FileMatch(path: $0)
    }
    let inside = CodeLine.file(Self.layout).filter {
      $0.text.localizedCaseInsensitiveContains(words)
    }.map { FileMatch(path: "\(Self.model)/pane-layout.ts", line: $0.new, text: $0.text) }
    return (named + inside, false)
  }

  func read(_ path: String, in project: String, from offset: Int) -> ProjectFilePart {
    if path.hasSuffix(".png") { return .binary(size: 48_210) }
    if path.hasSuffix("old-layout.ts") { return .missing }
    let data = Data(Self.text(of: path).utf8)
    return .bytes(data.dropFirst(offset), size: data.count, version: "1")
  }

  func repository(of project: String) -> ProjectRepository {
    ProjectRepository(branch: "split-panes", name: SampleGitHub.repository)
  }
}
