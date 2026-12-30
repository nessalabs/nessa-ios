# Work screens: ports, server calls and who owns what

The phone shows everything the desktop shows around a chat: changed files, project files, GitHub,
artifacts, terminals, the browser and handoffs, and starts work. This page is the contract the
screens and the gateway are built against at the same time.

## How a screen gets its data

- `Domain/Work/<Area>.swift` holds the area's values and its port. `ProjectWork` holds one port
  per area; a missing port or `WorkRefusal.notOffered` means the computer's Nessa is too old.
- `Infrastructure/Work/Sample<Area>.swift` answers with sample data in development builds.
  `Infrastructure/Work/Gateway<Area>.swift` answers from the gateway, through `workRequest` and
  `workAction`, and is added to `NessaGatewayClient.work`.
- A project's page gets a `ProjectPageContext`; an opened place gets a `WorkContext`. Screens open
  other places with `open(_:)` and chats with `openChat(_:)`, and never push routes.
- `ProjectPlace` names every place; `ProjectPlaceView` is the only list of which screen shows it.
- `WorkScreen` frames an opened place. It moves the actions to the right edge on an opened iPhone
  Duo, so screens don't lay those out themselves.
- Folding or opening an iPhone Duo makes a screen anew. What has to outlive that is kept outside it:
  a chat's review in `ChangeReviews`, an open file in `OpenFiles` until it is gone back from.

## Calls the gateway already has

| Port | Calls |
|---|---|
| Changes | `changes.list`, `changes.readFile`, `changes.getGuide` |
| GitHub | `github.getStatus`, `github.getFeed`, `github.getDescription`, `github.listComments`, `github.addComment` |
| Artifacts | `artifacts.list`, `artifacts.listVersions`, `artifacts.read`, `artifacts.markOpened` |
| Terminals | `terminals.list`, `terminals.listChanged`, `terminals.open`, `terminals.attach`, `terminals.detach`, `terminals.getHistory` and the event `terminals.outputAdded` (colored rows, live; the phone never asks for focus, so it never resizes a terminal a window is sizing), `terminals.write`, `terminals.rename`, `terminals.close` |
| Handoffs | `handovers.list`, `handovers.listAsks`, `handovers.listChanged`, `handovers.start`, `handovers.accept`, `handovers.decline`, `handovers.end` |
| Starting | `sessions.create`, `sessions.setModel`, `sessions.setApprovalMode`, `agents.listRuntimes` |
| Steps in a chat | `tools`, `plan` and `approvalModes` in the view of `sessions.followView` |

## New calls

Every id is a string; times are `…AtMs` milliseconds; `?` is optional; lists page with `after`
and `next`. A code in **Errors** is on top of `invalid_request` and `unavailable`. The rights are
the gateway's own; a paired phone has its owner's. Each write is recorded in the audit trail with
its target, who asked, and what changed.

### `projectFiles.*`, right `projects.read`

| Call | Params | Result | Errors |
|---|---|---|---|
| `projectFiles.list` | `{projectId, path, after?}` | `{items: [{path, kind: folder\|file, size?, change?: added\|modified\|deleted}], next?}` | `project_not_found`, `path_not_found`, `not_a_folder` |
| `projectFiles.search` | `{projectId, words}` | `{items: [{path, line?, text?}], truncated}` | `project_not_found` |
| `projectFiles.read` | `{projectId, path, offset, maxBytes}` | `{state: ready\|binary\|missing, size, offset, version, data?}` (`data` base64; `maxBytes` 1 to 32768) | `project_not_found` |
| `projectFiles.getBranch` | `{projectId}` | `{branch?, repository?}` (`owner/name` of the folder's GitHub remote) | `project_not_found` |
| `projects.listBranches` | `{projectId}` | `{items: [string], current?, truncated}` (current first, then newest commit first) | `project_not_found`, `not_a_repository` |

- `path` is relative to the project's folder, `""` for the folder itself, with `/` between parts.
  A path that leaves the folder, by `..`, by being absolute or through a link, is `path_not_found`.
- `list` gives folders first, then names in order, and leaves out what the repository ignores and
  `.git`. `search` looks at names and text, at most 200 results, the best names first.

### `github.*`

| Call | Right | Params | Result | Errors |
|---|---|---|---|---|
| `github.getPull` | `issues.manage` | `{repository, number}` | `{pull: GithubFeedPull, checksComplete, head, body, bodyTruncated, reviews: [{id (text), author, verdict: approved\|changes\|commented, body, bodyTruncated, notes, submittedAtMs}], reviewsTruncated, notesComplete, mergeable: ready\|blocked\|conflicts\|checking, methods: [squash\|merge\|rebase]}` | `github_not_connected`, `github_not_found`, `github_unreachable`, `github_rejected` |
| `github.listPullFiles` | `issues.manage` | `{repository, number, after?}` (`after` a number) | `{items: [{path, previousPath?, status: added\|modified\|deleted\|renamed, additions, deletions, patch?, patchTruncated}], next?, head?}` (`head` is the commit they were read at) | as `getPull` |
| `github.createIssue` | `issues.manage` | `{requestId, repository, title, body}` | `{issue: GithubFeedIssue}` | as `getPull` |
| `github.mergePull` | `issues.manage` | `{requestId, repository, number, head, method}` | `{merged: true, commit}` | those, `github_head_moved`, `github_not_mergeable` |

- `checksComplete` is false where not every check could be told. `checks` is then never `pass` on
  an open pull request whose checks could not all be read.
- `notesComplete` is false on a pull request with more than 1000 notes on lines. A review's `notes`
  may then be too low, so the phone says no number.
- `mergePull` and `createIssue` also refuse with `audit_unavailable`, when the computer can't keep its
  record of it. GitHub may have done it by then, so read again before asking again.
- `head` is the commit that was read. A merge names it, and GitHub refuses it once the branch has
  moved on, so nobody merges something they didn't see.

### `browserPages.*` and `localPages.*`

| Call | Right | Params | Result | Errors |
|---|---|---|---|---|
| `browserPages.list` | `projects.read` | `{projectId}` | `{items: [{pageId, title, address, open, visitedAtMs}], complete}` (200 at most, open ones first) | `project_not_found` |
| `localPages.request` | `terminals.manage` | `{requestId, projectId, port, method, path, headers, body?}` | `{status, headers: [{name, value}], size, truncated, body, answerId?}` (bodies base64) | `project_not_found`, `local_page_unreachable`, `local_page_timeout`, `local_page_port_refused` |
| `localPages.read` | `terminals.manage` | `{answerId, offset}` | `{body}` | `local_page_answer_gone` |
| `browserPages.publish` | the computer's own window only | its open and visited pages | `{}` | |

- One answer on the socket is 64 KiB at most. `projectFiles.read` is asked in order until `size`;
  another `version` means the file changed, so start again. A page's `body` is its first part,
  and `answerId` is there when `localPages.read` has the rest, until 30 seconds after the last
  read. A request's body is 32 KiB at most.
- `browserPages.list` is empty while Nessa isn't running on the computer. `open` pages are
  the project's tabs; the others are the browser's newest visits. Private tabs are never told.
- `localPages.request` reaches only `127.0.0.1` and `::1`, never the gateway's own ports, follows
  no redirect itself, and drops hop-by-hop headers. Streams and web sockets are not carried.

- `methods` is empty when the signed-in person may not merge there. Asking for the same merge
  again after a lost answer is safe. Every call may also refuse with `vault_locked`.

### `reviews.read`

- New optional `push: {remote, branch, commits: [{id, title}], more}` on a review of a git push the
  gateway could read: 20 commits at most, `more` the number left out.

### `sessions.create`

- New optional `base: {branch, ownCopy}`. With `ownCopy` the chat works in its own copy of the
  repository from `branch`; without, in the project's folder, which has to be on `branch`
  already. Errors: `branch_not_found` (also for a branch without the project's folder),
  `folder_on_other_branch`, `not_a_repository`, `environment_unavailable` (the copy couldn't be
  made), `environment_not_configured` (a gateway that keeps no copies: hosted, or on
  Windows), `unavailable` (a copy failed and may still be there for a moment; the same request can
  be sent again).

### `phoneAlerts.*`, a paired phone for itself

| Call | Params | Result |
|---|---|---|
| `phoneAlerts.set` | `{requestId, deviceToken, environment: development\|production, kinds: [needsYou\|finished\|failed\|handoff]}` | `{}` |
| `phoneAlerts.remove` | `{requestId}` | `{}` |

- An alert carries the computer, the chat and the kind, and no text of the chat. The phone reads
  the words itself. Sending goes through Nessa Cloud and Apple, which needs a key and goes live
  only with the owner's yes. Until then the phone shows alerts it makes itself while it is
  connected.

## The pieces

Each piece changes only its own folders and files; anything shared is asked for in the thread
that owns the base.

| Piece | Owns | Mock screens |
|---|---|---|
| Steps and approvals | `Work/Steps`, `Pages/NessaThreadView`, `Composites/PermissionCard`, `Domain/Work/Steps*`, tools and plan in `Domain/NessaConversation` | Main, Steps, Approve, Question |
| Review | `Work/Changes`, `Work/Shared/CodeLinesView`, `Domain/Work/{Changes,CodeLine}` | Changes, Guide, File, Notes, DuoChanges, DuoBeside |
| Files and GitHub | `Work/Files`, `Work/GitHub`, `Domain/Work/{ProjectFiles,GitHub}` | Files, Code, GitHub, Pull, DuoFiles, DuoPull |
| Artifacts and handoffs | `Work/Artifacts`, `Work/Handoffs`, their domain files | Artifacts, Artifact, Handoffs, Handoff, and the Duo ones |
| Terminals and browser | `Work/Terminals`, `Work/Browser`, their domain files | Terminals, Terminal, Browser, Page, and the Duo ones |
| Starting work and alerts | `Work/Start`, `Domain/Work/WorkStart`, alerts | New, Lock |
| Server calls | nessa-agent only | none |
| Base and Duo | everything else: navigation, `Work/Shared`, `Domain/Work/Project*`, tokens | Project, DuoProject, DuoPortrait, tasks |

A piece is done when its screens match the mock at the default and at the largest text size, on
an iPhone and in both Duo columns; its adapter answers from a real gateway for the calls that
exist; its pure rules have tests; and `scripts/verify.sh` passes.

## An agent's ask on the chat's row

`sessions.list` and the followed list carry `ask` (`OwnerAsk`) and `questions` (by key) on a row.
An ask is answered with `sessions.send`: the text is the label of the choice and `ifAskId` its
`askId`, so one that no longer waits is refused. For an ask with `access`, the first choice first
sets the chat's freedom with `sessions.setApprovalMode`, and is said once the chat has it. An ask
with `screeningDeadlineMs` and no `shownAtMs` is not shown yet, and choices with `picks` are left
out on the phone.
