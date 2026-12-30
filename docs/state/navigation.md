---
id: "navigation"
title: "Find and open a chat"
kind: "feature"
status: "implemented"
summary: "AppCoordinator, AppNavigation, and ShellChooser coordinate four top-level tabs, v2 feature screens, per-place workspace memory, and System/Light/Dark appearance."
parent: "nessa-ios"
sources:
  [
    "Sources/NessaFeatures/Presentation/App/AppCoordinator.swift",
    "Sources/NessaFeatures/Presentation/App/Navigation.swift",
    "Sources/NessaFeatures/Presentation/App/ShellChooser.swift",
    "Sources/NessaFeatures/Presentation/App/HomePaths.swift",
    "Sources/NessaFeatures/Presentation/App/WorkspaceColumns.swift",
    "Sources/NessaFeatures/Presentation/App/NessaRoute.swift",
    "Sources/NessaFeatures/Presentation/Features/Workspace/WorkspaceSidebar.swift",
    "Sources/NessaFeatures/Presentation/Features/Today/TodayCoordinator.swift",
    "Sources/NessaFeatures/Presentation/Features/Projects/ProjectsCoordinator.swift",
    "Sources/NessaFeatures/Presentation/Features/Project/ProjectCoordinator.swift",
    "Sources/NessaFeatures/Presentation/Features/Tasks/TasksCoordinator.swift",
    "Sources/NessaFeatures/Presentation/Features/Artifacts/ArtifactsCoordinator.swift",
    "Sources/NessaFeatures/Presentation/Features/Settings/SettingsCoordinator.swift",
    "Sources/NessaFeatures/Presentation/Features/Settings/AppearanceScreen.swift",
    "Sources/NessaFeatures/Presentation/Pages/NessaMessagesView.swift",
    "Sources/NessaFeatures/Domain/AgentsGlance.swift",
  ]
sourceRevision: "071917987d693d06dbcb25bb115b60419abf150d"
diagramLinks: {}
---

# Find a chat and move between screens

`NessaMessagesView` is a thin entry point delegating to `AppCoordinator`, which owns
app-wide stores, connection lifecycle, sheets, alerts, and the persisted
`NessaAppearance` preference (**System**, **Light**, or **Dark**) applied at the root.
`AppNavigation` holds in-memory routing state (`HomePaths`, active project place tabs,
sidebar state, and Duo detail expansion), while `ShellChooser` measures window size and
keyboard-stripped safe-area insets to choose `NessaTabShell` or
`NessaWorkspaceShell` without branching on device names. `NessaTabShell`, for windows
one page wide, is the system's own tab bar: at the foot of a phone, and in the outer edge of a
closed Duo or of either half of an opened one in split view. An opened page puts the tabs away,
except on the left edge, where nothing else stands. New chat is the button at the bar's end.

Top-level navigation has four persistent tabs — **Today**, **Projects**, **Tasks**, and
**Artifacts** — each backed by a pure v2 feature screen and coordinator (`TodayCoordinator`,
`ProjectsCoordinator`, `TasksCoordinator`, `ArtifactsCoordinator`) with its own independent
navigation stack in `HomePaths`. Reselecting the active tab pops back to its root;
switching tabs preserves each tab's stack. If a live phone has no linked desktop and no
usable connection, Today offers pairing. Search (`SearchCoordinator`) searches across
chats, projects, and computers from Today and Projects. Beside the tabs there is no sidebar:
Settings (`SettingsCoordinator`, including `AppearanceScreen`) open from Today, which with
several computers also has the choice of whose work all tabs show. An opened Duo has no tabs
and a sidebar instead (`WorkspaceSidebar`), with Today, Tasks, Artifacts, each project, the
chats in no project, the choice of computer and Settings. A pinned project stands before the
others in both. Press and hold a chat in
any list to archive or delete it (`ChatMenus`); a project's coordinator stays with its project.
A chat that is gone leaves every tab with all that was opened from it. New chat is one sheet
(`NewChatScreen`, asked for through `AppNavigation.newChat`), whichever screen asks for it.

On wide workspaces (`WorkspaceStyle.fits`), `WorkspaceColumns` projects the active tab's
stack into list and detail columns so folding, opening, or rotating preserves the person's
place. There the tab's own page stands as the list, the sidebar steps aside for Settings, and
what opens takes one half while the list, with the sidebar where it is shown, takes the other
(`NessaWorkspaceLayout`); with the sidebar away, a list beside something open is narrower.
Today opens beside its first waiting question (`AppNavigation.settleTodayQuestion`) once each
computer's first announcement is read (`GatewaysViewModel.waitsAreRead`), so no other question
shows before it; a computer out of reach for some seconds is not waited for. It stays while it waits and is followed by the next. The right edge (`NessaEdgeRail`) holds the places of the project the opened thing belongs to.
A project (`ProjectCoordinator`) lists its coordinator first and opens on it. On a phone the
same places are one row of icons, the coordinator first (`ProjectPlacesRow`). Where the system
keeps the window's outer edge for controls (a closed Duo, or half of an opened one) they stand
there instead of the tabs (`NessaEdgeTabs`), below Back and the page's own buttons
(`NessaBarItems`). Non-chat project places — **Files**, **GitHub**, **Terminal**,
**Browser**, and **Handoffs** — start empty (`NessaEmptyPlace`) instead of forcing the
coordinator chat beside every list, and `HomePaths` remembers the last opened detail per
`(project, place)`.

When you start from New chat, `OutgoingMessagesViewModel` names the conversation at once, its
thread (`NessaThreadView`) opens with the message in it, and the chat is made and the message
sent behind it. Creating a chat and sending its first message are separate operations, so an
empty created chat can exist even if the later send fails. The first message is held in
memory, not in a durable outbox. If the chat can't be made and nobody is looking at it, the
message comes back the next time New chat opens, with its computer and project.

```mermaid
flowchart TD
  App[AppCoordinator + ShellChooser] --> Tabs["Tabs (Today, Projects, Tasks, Artifacts)"]
  App --> Sidebar[Sidebar, on an opened Duo]
  Tabs --> Today[Today: Questions + Working now]
  Tabs --> Projects[Projects + Not in a project]
  Tabs --> Tasks[Tasks across projects]
  Tabs --> Artifacts[Artifacts across projects]
  Projects --> Project[Project: Coordinator, Chats, Files, GitHub, Terminal, Browser, Handoffs]
  Tabs --> NewChat[New chat sheet]
  Today --> Settings
  Sidebar --> NewChat
  Sidebar --> Settings[Settings + Appearance]
  NewChat --> Thread[NessaThreadView]
```

A decision lists every answer with a letter, on its page (`DecisionDetailView`), on Today's card
and on the card in its chat. The bar under them (`AnswerBar`) goes with the answer picked by its letter or its card, named by that letter. The recommended one
is picked from the start; nothing is preselected for leave to run a tool, or where an answer grants the agent more
from then on. An answer gone with waits one second, in which Undo takes it back; leaving
it or the app sends it at once. "Read more" on a card in a chat opens the page as a place of its own
(`ProjectPlace.question`), so a chat its words lead to goes over it and Back returns to it.
A linked chat always opens over the link, also where it is open further down already
(`AppNavigation.follow`), and over a question an opened Duo shows beside Today by itself.

`AgentsGlance` combines listed chats with known waiting permission reviews. An announcement
can omit an older review, so a previously read waiting review still matters.
A chat with no explicit channel is in no channel: it is listed under "Not in a project".
Opening a row uses the conversation ID; multiple conversations may belong to one agent.

Navigation uses a stack per tab. The sidebar replaces the active stack, except that Settings
open over it and Back leads to what was open; a back gesture
removes one destination. Changing the delivery scope prunes only routes and per-place
memory belonging to the affected gateways so a thread from an old connection is not kept
as the active destination. New chat closes when that happens to the computer chosen in it. Backgrounding the app asks the connection owner to retire;
becoming active asks it to resume under the saved automatic-connection setting. This is
not a promise about OS force-kill.

[Connection](services/connection/session.md) owns network recovery.
[Create and send](services/chat/delivery.md) owns durable request identity.
Navigation, feature value projections, and appearance state are source-reviewed here,
with Swift Testing unit suites covering `HomePaths`, `WorkspaceColumns`, `ProjectPageTab`,
`ShellChooser`, `TodayProjectsValues`, `WorkspaceSidebarValues`, `TasksArtifactsValues`,
`ProjectPlacesValues`, `TerminalsBrowserValues`, and `SettingsValues`.
