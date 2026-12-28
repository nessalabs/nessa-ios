import Foundation

/// One made-up change, the one the app's mock shows: six files, a guide in three parts.
actor SampleChanges: ChangesGateway {
  private struct Sample {
    let file: ChangedFile
    let old: String
    let new: String
  }

  func changes(in chat: String) -> ChangeList {
    let files = Self.samples.map(\.file)
    return ChangeList(
      state: .ready, version: "sample", root: "/sample/nessa-agent", repository: "nessa-agent",
      branch: "split-panes", base: "main", files: files, count: files.count,
      additions: files.reduce(0) { $0 + $1.additions },
      deletions: files.reduce(0) { $0 + $1.deletions })
  }

  func guide(in chat: String) -> ChangeGuide? {
    ChangeGuide(
      title: "Up to four chats side by side",
      summary: "The chat area splits into panes that share its width. A chat dropped on a full "
        + "area takes the place of the one under it.",
      points: [
        "With no panes open, the share is worked out from zero. Nothing calls it that way today.",
        "Saved layouts from before have no panes, and open with one.",
        "A fifth chat replaces a pane without asking.",
      ],
      parts: [
        .init(
          id: 0, title: "Panes share the width",
          text: "A pane used to have no size of its own. It now takes an equal share of the chat "
            + "area, so resizing the window keeps the proportions. Four is the most.",
          files: [.init("src/desktop/workspace/model/pane-layout.ts", lines: 1...7)]),
        .init(
          id: 1, title: "The view draws them",
          text: "The split view takes the shares, and each pane says which side a chat is dropped on.",
          files: [
            .init("src/desktop/workspace/ui/split-panes.tsx"),
            .init("src/desktop/workspace/ui/panes.css"),
          ]),
        .init(
          id: 2, title: "The layout is saved",
          text: "The gateway keeps each pane with its share.",
          files: [.init("crates/nessa-workspace/src/layout.rs")]),
      ],
      smaller: .init(
        summary: "The old columns are gone, and the decision is written down.", groups: [],
        rest: "Other files"),
      version: "sample", root: "/sample/nessa-agent")
  }

  func contents(of file: ChangedFile, in chat: String, version: String)
    -> (old: ChangedFileText, new: ChangedFileText)
  {
    guard let sample = Self.samples.first(where: { $0.file.path == file.path }) else {
      return (.missing, .missing)
    }
    return (.text(sample.old), .text(sample.new))
  }

  private static let samples = [
    Sample(
      file: ChangedFile(
        path: "src/desktop/workspace/ui/split-panes.tsx", status: .modified, additions: 11,
        deletions: 4, oldBlob: "a0", newBlob: "b0"),
      old: """
      import { SplitView } from "@nessa-ui/react/split-view"
      import { Pane } from "./pane"

      export function SplitPanes({ panes }: { panes: string[] }) {
        return (
          <SplitView orientation="horizontal">
            {panes.map((id) => (
              <Pane key={id} id={id} />
            ))}
          </SplitView>
        )
      }
      """,
      new: """
      import { SplitView } from "@nessa-ui/react/split-view"
      import { Pane } from "./pane"
      import { fractionsFor, MAX_PANES } from "../../model/pane-layout"

      export function SplitPanes({ panes, onDrop }: SplitPanesProps) {
        const fractions = fractionsFor(panes)
        return (
          <SplitView orientation="horizontal" sizes={fractions}>
            {panes.slice(0, MAX_PANES).map((id) => (
              <Pane key={id} id={id} onDrop={onDrop} />
            ))}
          </SplitView>
        )
      }

      interface SplitPanesProps {
        panes: string[]
        onDrop: (target: string, edge: "left" | "right") => void
      }
      """),
    Sample(
      file: ChangedFile(
        path: "src/desktop/workspace/ui/panes.css", status: .modified, additions: 6,
        deletions: 2, oldBlob: "a1", newBlob: "b1"),
      old: """
      .panes {
        display: grid;
        gap: 1px;
        min-width: 24rem;
      }

      .pane {
        overflow: hidden;
        min-width: 24rem;
      }
      """,
      new: """
      .panes {
        display: grid;
        gap: 1px;
        min-width: 20rem;
      }

      .pane {
        overflow: hidden;
        min-width: 0;
      }

      .pane[data-drop="left"] {
        background: linear-gradient(90deg, var(--drop), transparent);
      }
      """),
    Sample(
      file: ChangedFile(
        path: "src/desktop/workspace/ui/legacy-columns.tsx", status: .deleted, additions: 0,
        deletions: 5, oldBlob: "a2"),
      old: """
      export function LegacyColumns() {
        return (
          <div className="columns" />
        )
      }
      """,
      new: ""),
    Sample(
      file: ChangedFile(
        path: "src/desktop/workspace/model/pane-layout.ts", status: .added, additions: 15,
        deletions: 0, newBlob: "b3"),
      old: "",
      new: """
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
      """),
    Sample(
      file: ChangedFile(
        path: "crates/nessa-workspace/src/layout.rs", status: .modified, additions: 10,
        deletions: 3, oldBlob: "a4", newBlob: "b4"),
      old: """
      use serde::{Deserialize, Serialize};

      /// How a workspace is laid out.
      #[derive(Clone, Serialize, Deserialize)]
      pub struct Layout {
          pub sidebar: u16,
          pub width: u16,
      }

      pub const STEP_1: u16 = 40;
      pub const STEP_2: u16 = 80;
      pub const STEP_3: u16 = 120;
      pub const STEP_4: u16 = 160;
      pub const STEP_5: u16 = 200;
      pub const STEP_6: u16 = 240;
      pub const STEP_7: u16 = 280;
      pub const STEP_8: u16 = 320;

      impl Layout {
          pub fn new(sidebar: u16, width: u16) -> Self {
              Self { sidebar, width }
          }
      }
      """,
      new: """
      use serde::{Deserialize, Serialize};

      /// How a workspace is laid out.
      #[derive(Clone, Serialize, Deserialize)]
      pub struct Layout {
          pub sidebar: u16,
          pub panes: Vec<Pane>,
      }

      /// One pane, and its share of the chat area.
      #[derive(Clone, Serialize, Deserialize)]
      pub struct Pane {
          pub chat: String,
          pub fraction: f32,
      }

      pub const STEP_1: u16 = 40;
      pub const STEP_2: u16 = 80;
      pub const STEP_3: u16 = 120;
      pub const STEP_4: u16 = 160;
      pub const STEP_5: u16 = 200;
      pub const STEP_6: u16 = 240;
      pub const STEP_7: u16 = 280;
      pub const STEP_8: u16 = 320;

      impl Layout {
          pub fn new(sidebar: u16) -> Self {
              Self { sidebar, panes: Vec::new() }
          }
      }
      """),
    Sample(
      file: ChangedFile(
        path: "docs/adr/0912-split-panes.md", status: .added, additions: 10,
        deletions: 0, newBlob: "b5"),
      old: "",
      new: """
      # Split panes

      Status: accepted

      The chat area holds up to four chats side by side. Each pane keeps a fraction of
      the width, so resizing the window keeps the proportions.

      A fifth chat replaces the pane it is dropped on.

      ## Why four
      """),
  ]
}
