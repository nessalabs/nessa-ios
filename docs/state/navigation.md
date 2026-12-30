---
id: "navigation"
title: "Find and open a chat"
kind: "feature"
status: "implemented"
summary: "AppCoordinator, AppNavigation, and ShellChooser coordinate four top-level tabs, per-place workspace memory, and the sidebar."
parent: "nessa-ios"
sources:
  [
    "Sources/NessaFeatures/Presentation/App/AppCoordinator.swift",
    "Sources/NessaFeatures/Presentation/App/Navigation.swift",
    "Sources/NessaFeatures/Presentation/App/ShellChooser.swift",
    "Sources/NessaFeatures/Presentation/App/HomePaths.swift",
    "Sources/NessaFeatures/Presentation/App/WorkspaceColumns.swift",
    "Sources/NessaFeatures/Presentation/Pages/NessaMessagesView.swift",
    "Sources/NessaFeatures/Presentation/Pages/NessaHomeView.swift",
    "Sources/NessaFeatures/Presentation/Pages/ChannelChatsView.swift",
    "Sources/NessaFeatures/Presentation/Pages/AgentsView.swift",
    "Sources/NessaFeatures/Presentation/Pages/NessaSidebar.swift",
    "Sources/NessaFeatures/Domain/AgentsGlance.swift",
  ]
sourceRevision: "bd71511"
diagramLinks: {}
---

# Find a chat and move between screens

`NessaMessagesView` is a thin entry point delegating to `AppCoordinator`, which owns
app-wide stores, connection lifecycle, sheets, and alerts. `AppNavigation` holds in-memory
routing state (`HomePaths`, active project place tabs, sidebar state, and Duo detail
expansion), while `ShellChooser` measures window size and keyboard-stripped safe-area
insets to choose `NessaPhoneShell`, `NessaClosedDuoShell`, or `NessaWorkspaceShell`
without branching on device names.

Top-level navigation has four persistent tabs — **Today**, **Projects**, **Tasks**, and
**Artifacts** — each with its own independent navigation stack in `HomePaths`. Reselecting
the active tab pops back to its root; switching tabs preserves each tab's stack. If a live
phone has no linked desktop and no usable connection, Today offers pairing. The sidebar
opens Decisions, Agents, Tasks, individual channels, a new chat, and Settings. A channel
contains chats; it is not another gateway connection.

On wide workspaces (`WorkspaceStyle.fits`), `WorkspaceColumns` projects the active tab's
stack into list and detail columns so folding, opening, or rotating preserves the person's
place. A project's Chats tab opens on its coordinator chat (or last opened chat); non-chat
project places (Files, GitHub, Terminal, Browser, Handoffs) start empty (`NessaEmptyPlace`)
instead of forcing the coordinator chat beside every list, and `HomePaths` remembers the
last opened detail per `(project, place)`.

When you send from Home or a channel, the screen first creates a conversation, then opens
its thread and hands the captured text and attachments to that thread's composer. Creating
a chat and sending its first message are separate operations. An empty created chat can
therefore exist even if the later send fails. The first-message handoff is in-memory
navigation state, not a durable outbox.

```mermaid
flowchart TD
  App[AppCoordinator + ShellChooser] --> Tabs["Tabs (Today, Projects, Tasks, Artifacts)"]
  App --> Sidebar[Sidebar]
  Sidebar --> Agents[Agents grouped by attention]
  Sidebar --> Channel[Channel chats]
  Sidebar --> Settings[Connection and archived chats]
  Tabs --> Create[Create chat]
  Channel --> Create
  Create --> Thread[Thread receives first draft]
  Agents --> Thread
  Thread --> Send[Send through chat owner]
```

Agents combines listed chats with known waiting permission reviews. An announcement
can omit an older review, so a previously read waiting review still matters.
A chat with no explicit channel is in no channel: it is listed with the chats, not
under a project. Opening a row uses the conversation ID; multiple conversations may
belong to one agent. Agent details summarize its identity, available models and
associated information; they do not register a new external provider.

Navigation uses a stack per tab. The sidebar replaces the active stack; a back gesture
removes one destination. Changing the delivery scope prunes only routes and per-place
memory belonging to the affected gateways so a thread from an old connection is not kept
as the active destination. Backgrounding the app asks the connection owner to retire;
becoming active asks it to resume under the saved automatic-connection setting. This is
not a promise about OS force-kill.

[Connection](services/connection/session.md) owns network recovery.
[Create and send](services/chat/delivery.md) owns durable request identity.
Navigation and the first-message handoff are source-reviewed here, with Swift Testing
unit suites covering `HomePaths`, `WorkspaceColumns`, `ProjectPageTab`, and
`ShellChooser`.
