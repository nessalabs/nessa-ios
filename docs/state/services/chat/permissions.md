---
id: "chat-permissions"
title: "Answer a permission request"
kind: "flow"
status: "implemented"
summary: "The phone fetches each review and sends one of its offered answers."
parent: "chat"
sources:
  [
    "Sources/NessaFeatures/Application/ReviewDetails.swift",
    "Sources/NessaFeatures/Application/PermissionReviewReading.swift",
    "Sources/NessaFeatures/Presentation/Composites/PermissionCard.swift",
    "Sources/NessaFeatures/Domain/DecisionAnswer.swift",
    "Sources/NessaFeatures/Domain/WaitingReviews.swift",
    "Sources/NessaFeatures/Domain/AgentsGlance.swift",
    "Sources/NessaFeatures/Presentation/ViewModels/MessagesViewModel.swift",
  ]
sourceRevision: "28efdaaf9eb77b7da31de446557fa7cb18e839e3"
diagramLinks: {}
---

# Answer a waiting permission request

When an agent needs a decision, the phone shows a permission card. Choose one of
the options the gateway supplied. The phone names the exact review in its answer;
it does not invent a broader approval or silently choose an option.

The live announcement lists review keys, not the full question. The application
reads each review's details before showing its card. It caches a successful read
by conversation and review key and shares an in-flight read between callers.
A failed read is retried after five seconds instead of on every incoming frame.
A view that no longer lists a review removes it from the cache.

```mermaid
flowchart TD
  Announced[Waiting review key] --> Read[Read this review]
  Read --> Card[Show offered options]
  Read --> Missing[Read failed: card omitted for now]
  Missing --> Read
  Card --> Answer[Connected current conversation answers exact review]
  Card --> Offline[Not connected: say it was not sent]
  Offline --> Card
  Answer --> Taken[Gateway took it: the card goes]
  Answer --> Lost[No reply: read the conversation again]
  Lost --> Taken
  Lost --> Card
```

Agents combines announcement evidence with previously read waiting reviews, since
a bounded announcement can leave older reviews out. An announcement alone is not
proof that all other chats have no waiting decisions.

An answer ends as `DecisionAnswer`: taken, or failed with the reason in plain
words. The card says Sending… and offers no second answer until one of them is
known. It goes only when the gateway took the answer, and the queue of decisions
moves on only then. When the reply is lost, the phone reads the conversation
again: a review that no longer waits counts as taken, since this answer landed or
another device answered first. Otherwise the card stays with an alert.

This page describes permission reviews. General agent questions are unfinished
product work, not another implemented answer flow. Review caching and waiting
review behavior have Swift tests; there is no separate TLA model on this page.
