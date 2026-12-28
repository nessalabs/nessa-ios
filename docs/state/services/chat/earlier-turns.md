---
id: "chat-earlier-turns"
title: "Read older turns and see a retried message once"
kind: "statechart"
status: "implemented"
summary: "Scrolling back reads the turns before the view a page at a time; a message the gateway sends again shows as one."
parent: "chat"
sources:
  [
    "Sources/NessaFeatures/Domain/EarlierPaging.swift",
    "Sources/NessaFeatures/Domain/EarlierTurns.swift",
    "Sources/NessaFeatures/Domain/OpeningTurns.swift",
    "Sources/NessaFeatures/Domain/RetryChains.swift",
    "Sources/NessaFeatures/Application/EarlierTurnsReading.swift",
    "Sources/NessaFeatures/Presentation/ViewModels/MessagesViewModel.swift",
    "Sources/NessaFeatures/Presentation/Pages/NessaThreadView.swift",
    "Sources/NessaFeatures/Presentation/Composites/EarlierMessagesRow.swift",
    "Tests/NessaFeaturesTests/EarlierPagingTests.swift",
    "Tests/NessaFeaturesTests/OpeningTurnsTests.swift",
    "Tests/NessaFeaturesTests/RetryFoldTests.swift",
  ]
sourceRevision: "49fa83cebe738d6278b995a550927bf3d484a9e4"
diagramLinks: {}
model:
  {
    "spec": "tla/EarlierPaging.tla",
    "config": "tla/EarlierPaging.cfg",
  }
---

# Read older turns and see a retried message once

A chat's view lists only its newest turns. When turns came before them, the view
says `earlier`, and its first turn may start partway (`startsAt`). As you scroll
near the top, the phone reads the turns before it with
`sessions.getEarlier`, one page at a time, and puts them above what you are
reading without moving it.

## Who owns what

- The gateway owns the view and the history. The phone never guesses a turn.
- `EarlierPaging`, one per chat, owns what was read before the view (`held`) and
  the one read under way. `MessagesViewModel` only runs the reads it asks for and
  hands back the answers.
- Every change to `held` bumps its version. A read carries the version it was asked
  under, and its answer is dropped if the version moved on. Letting the chat's view
  go resets its paging, so a late answer changes nothing.

## What happens

```mermaid
stateDiagram-v2
  [*] --> Recent: view with earlier
  Recent --> Reading: reader nears the top
  Reading --> Held: page arrives (same version)
  Reading --> Recent: page fails, Try again shown
  Held --> Reading: reader nears the top, more before
  Held --> GapReading: view moved on, previous frame did not draw the stretch
  Held --> Held: view moved on, previous frame drew the stretch
  GapReading --> Held: gap pages arrive
  GapReading --> Lost: gap read fails
  Lost --> GapReading: next view, or the reader asks
  Reading --> Unpageable: gateway refuses the point
  Unpageable --> Recent: a view that lists everything
  Held --> Complete: no more before
  Held --> Recent: reader leaves the chat
```

Leaving the chat lets go of what was read before its view, so it opens again at
its newest turns and lays out only those. A chat covered by another screen, or
still open in the other tab, was not left. The pages go once the screen is out of
sight, not while it slides away.

A chat opens with only the newest turns that surely fill the screen (`OpeningTurns`).
The older ones of its view join above, two at a time, once it has slid in and
while no finger and no new message moves it. Nothing before the view is asked for
until they are all drawn.

Pieces of one turn join at their seam. When the newer piece starts partway
through a part (`startsAt.byte > 0`), its first part continues the older piece's
last part, counted in UTF-8 bytes. The joined turn keeps the person's message from
the older piece and the status from the newer.

A refusal (`invalid_request`) means the history the view came from is not the one
the gateway holds. What was read is let go, and the chat says some earlier
messages can't be shown until a view lists everything.

## Retried messages

When the gateway sends a failed turn again, each try is its own turn, linked by
`resumedFrom`. The phone folds a chain into one message under its first try: the
person's words once, every try's replies in order, and one quiet line above it
("Retrying in 5 s · try 2", "Retrying · try 2", "Retried 1 time", "Failed after
4 tries"). The line is read from the newest try alone (`resumeAttempt`,
`retryOwed`, `retryAtMs`), so a view that lists only part of a chain still counts
right. A failure the gateway will retry is not shown as a failure. Stop stops the
newest try.

## What a saved reaction or reply link is keyed by

Reading further back and folding tries both change where the shown window
starts, so any name made from the window (the row's first try, a bubble's first
fragment) changes too. Nothing saved uses such a name. Saved keys use only the
gateway's terms, which never change:

- the agent's text: `execution:offset`, one per part (the gateway's offset of a
  part within its own execution);
- the person's message: `execution:user`, `:photos`, `:file:i`, `:upload:i`.

A shown bubble answers to the anchor of every part it holds, and a folded row
answers to each of its tries (`NessaTurn.executions`). `ConversationReplies`
indexes every anchor to the message showing it, so a reaction or reply link
saved under any anchor finds its message however much has been read in front
of it. The names SwiftUI draws by are rebuilt from one snapshot and are never
saved; when one changes, the cost is a redraw.

## How it was checked

- **Model.** `EarlierPaging.tla` (history positions, a moving view, one read at a
  time, stale, failed and refused answers, a reader who leaves) holds `HeldBeforeView`,
  `HoleReadOrSaid` and `HeldOnlyGrows` over 4,454 states at
  `Max = 6, Page = 2, Leaves = 8`.
  Three negative controls each break their rule: taking stale answers, not saying a
  failed gap, and a view that never asks for its gap.
- **Swift.** `EarlierPagingTests` runs 400 random histories with multi-byte text,
  cut anywhere a gateway may cut, while the view moves on, the reader leaves and
  comes back, and answers arrive late or fail; a refusal has a test of its own. Whenever what was read
  meets the view, the reader sees exactly one stretch of history; a hole nobody reads is said; and once reads get
  through, scrolling back reaches the first turn. `RetryFoldTests` covers every
  chain of up to four tries with every ending, and checks that a bubble that
  gains earlier parts, and a person's message folded under an earlier try, are
  still found by the anchor they were saved under (indexing only the shown name
  fails it).
