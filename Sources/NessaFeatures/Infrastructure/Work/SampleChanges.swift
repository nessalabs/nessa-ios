import Foundation

actor SampleChanges: ChangesGateway {
  private static let old = """
    export function nextPane(count: number) {
      return count + 1
    }
    """
  private static let new = """
    export const maxPanes = 4

    export function nextPane(count: number) {
      return Math.min(count + 1, maxPanes)
    }
    """
  private static let files = [
    ChangedFile(
      path: "src/desktop/workspace/ui/panes/split-panes.tsx", status: .modified, additions: 24,
      deletions: 6, oldBlob: "a1", newBlob: "b1"),
    ChangedFile(
      path: "src/desktop/workspace/model/pane-layout.ts", status: .modified, additions: 3,
      deletions: 1, oldBlob: "a2", newBlob: "b2"),
    ChangedFile(
      path: "src/desktop/workspace/model/pane-layout.test.ts", status: .added, additions: 31,
      deletions: 0, newBlob: "b3"),
    ChangedFile(
      path: "src/desktop/workspace/ui/old-panes.css", status: .deleted, additions: 0,
      deletions: 6, oldBlob: "a4"),
  ]

  func changes(in chat: String) -> ChangeList {
    ChangeList(
      state: .ready, version: "sample", repository: "nessa-agent", branch: "split-panes",
      base: "main", files: Self.files, count: Self.files.count,
      additions: Self.files.reduce(0) { $0 + $1.additions },
      deletions: Self.files.reduce(0) { $0 + $1.deletions })
  }

  func guide(in chat: String) -> ChangeGuide? {
    ChangeGuide(
      title: "Up to four chats side by side",
      summary: "The chat area splits into panes, and stops at four.",
      points: ["A fifth chat replaces the oldest pane."],
      parts: [
        .init(
          id: 0, title: "The rule", text: "Four is the most that stays readable.",
          paths: [Self.files[1].path, Self.files[2].path]),
        .init(id: 1, title: "The panes", text: "They share the width.", paths: [Self.files[0].path]),
      ], rest: "One old style file is gone.")
  }

  func contents(of file: ChangedFile, in chat: String, version: String)
    -> (old: ChangedFileText, new: ChangedFileText)
  {
    (
      .text(file.status == .added ? "" : Self.old), .text(file.status == .deleted ? "" : Self.new)
    )
  }
}
