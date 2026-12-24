---
id: "connection-subscriptions"
title: "Follow live changes"
kind: "statechart"
status: "implemented"
summary: "The phone names each follow, so what an earlier one is told late is
  never shown."
parent: "connection"
sources:
  [
    "Sources/NessaFeatures/Infrastructure/GatewayFollows.swift",
    "Sources/NessaFeatures/Application/ConversationFollowing.swift",
    "Sources/NessaFeatures/Application/MessagingService.swift",
    "Tests/NessaFeaturesTests/LiveFeedTests.swift",
  ]
sourceRevision: "04c2fb87a1bcc097e16de107ec097e736c7351dd"
diagramLinks: {}
model: { "spec": "tla/FollowNames.tla", "config": "tla/FollowNames.cfg" }
diagramDetails:
  [
    {
      "diagram": 0,
      "node": "Again",
      "section": "Going on after the gateway ends a follow",
    },
    {
      "diagram": 0,
      "node": "Ended",
      "section": "An ended follow is not deleted history",
    },
  ]
modelCheck:
  sourceRevision: "04c2fb87a1bcc097e16de107ec097e736c7351dd"
  checker: tlc-1.7.4
  date: 2026-12-24T04:09:17.504Z
  config: tla/FollowNames.cfg
  modelDigest: df927b0c492171b9d2cc86b9b50034854fa768e9f87737cc2bfc6e6af3b70bf8
  states: 53
  held:
    - OnlyTheCurrentAskIsShown
    - WhatIsLeftIsStopped
  broke: []
  unchecked: []
---

# Follow the inbox and current thread

While connected, the phone follows the list of chats, one visible thread, and the
tasks while they are open. All three use one loop, `GatewayFollows`. The phone
makes the name of each follow and sends it with the request, so nothing the
gateway tells can arrive before its name is known.

```mermaid
stateDiagram-v2
  [*] --> Following: The phone names it and asks
  Following --> Following: follows.changed with this name
  Following --> Again: follows.ended, again
  Again --> Following: A pause, a new name, asked from the last place
  Following --> Ended: The gateway refuses, or it could not be read
  Following --> Left: The screen closes or shows another chat
  Again --> Left: The screen closes
  Left --> [*]: follows.stop
```

A name no longer followed is ignored. A new thread replaces the one before it at
once, without waiting for the gateway to confirm that the old one stopped. What
cannot be read ends only its own follow. The gateway answers a follow, or a stop, as
soon as it reads it, so one that stays unanswered for thirty seconds closes the
connection and the application connects again. Tasks that are taken but never come
whole end after thirty seconds too, and the connection stays.

The list, and the tasks, start whole and then tell only what changed; the phone
shows a start once all of it arrived. A thread is always told whole. While the
gateway still reads a long history in, its views are marked as unfinished: the
phone shows them only when it has nothing whole to show, and never goes on from
one. Only whole views are kept in the phone's cache, so a restored chat is whole too. A slow screen keeps only the newest list or view. Every change to a task is
kept. What a person changed, and the gateway has not answered yet, stays shown when
the tasks start whole again.

`FollowNames` models one follow asked at most twice, with stops and changes on the
wire. It checks that only what the current ask is told is shown, and that once a
follow is left and everything sent has arrived, the gateway follows nothing for it.
Controls show frames of an earlier ask, or leave without a stop. A lost
connection, the pauses and the reading of frames are left to tests.

## Going on after the gateway ends a follow

The gateway may end a follow and say that asking again helps, such as when it fell
behind. The phone waits a quarter of a second, longer each time up to ten seconds,
and asks again from the last place it was told.

## An ended follow is not deleted history

A refusal is final, also when it comes before the follow is answered: the phone
shows it and does not ask again. Persisted
conversation history is a different owner. After a lost connection, the
application follows again once it is connected. The thread is told whole again, and
its last whole view stays shown until then.
