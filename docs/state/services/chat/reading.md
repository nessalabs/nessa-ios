---
id: "chat-reading"
title: "Read replies and react"
kind: "feature"
status: "implemented"
summary: "Transcript presentation, quoted replies and local reactions have different persistence boundaries."
parent: "chat"
sources:
  [
    "Sources/NessaFeatures/Presentation/Pages/NessaThreadView.swift",
    "Sources/NessaFeatures/Presentation/Pages/ThreadScrollMetrics.swift",
    "Sources/NessaFeatures/Presentation/Composites/MessageContextOverlay.swift",
    "Sources/NessaFeatures/Presentation/Composites/ReplyThreadView.swift",
    "Sources/NessaFeatures/Domain/MessageReply.swift",
    "Sources/NessaFeatures/Domain/ConversationReplies.swift",
    "Sources/NessaFeatures/Presentation/ViewModels/MessagesViewModel.swift",
  ]
sourceRevision: "b16483812af081b0a4ec0acc74d88df6724ee0fc"
diagramLinks: {}
---

# Read replies and keep local reactions

The thread displays streamed conversation replacements, typing indicators and
message artifacts. Long-press a message to react, reply or copy. Reply inserts
quoted context into the outgoing text; the current gateway does not receive a
separate universal reply-graph command. The phone retains local reply links so it
can group known turns for this connection.

A reaction is a local preference keyed by conversation and stable message ID.
Tapping the same emoji removes it; another emoji replaces it. These marks are not
sent to the gateway or synchronized to another phone. Unread, mute and pin choices
are also local preferences. The pin policy keeps at most three distinct IDs.
Mute does not configure remote push notifications, which are not implemented.

The scroll view tracks whether the reader is near the newest content and offers
Jump to latest. Bottom geometry subtracts visible container height and top inset;
it does not add the bottom inset again. Photo stacks and full-screen viewers own
their horizontal gestures, while navigation preserves back gestures. Reduce
Motion affects typing and transition animations. These are presentation concerns,
not remote message-ordering guarantees.

Markdown renders text into the app's message components. File artifacts show
original metadata rather than pretending there is a local executable path.
[Media](../media/README.md) explains why a remote photo can have an unavailable
placeholder even when its message exists.

A reply can name another chat. A full chat id shows as that chat's title of now, and words an
agent linked to `nessa://session/<chat>` stay as written; both follow the chat's agent
(`ChatWords`). Tapping one opens the chat over the one it is named in, so Back returns. An
address with `/turn/<turn>` also brings that message into view and marks it for a moment:
older turns are read until it is there, and where it can't be found the chat stays at its newest
message and says so. A chat this person can't open leaves plain words, and no `nessa:` address
reaches the browser. A tap only opens; it sends and changes nothing.

A message another chat's agent wrote says which chat. The gateway's report of how a chat it was
given work ended is one line with that chat, read only where the gateway names the same chat and
turn as its writer (`ThreadReport`).

Source and Swift tests cover reply projection, preferences, markdown blocks,
scroll arithmetic and photo swipe decisions. The current run did not exercise
a simulator's gestures, VoiceOver or visual layout. No TLA proof is claimed for
these presentation contracts.
