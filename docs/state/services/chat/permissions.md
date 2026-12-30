---
id: "chat-permissions"
title: "Answer a permission request"
kind: "flow"
status: "implemented"
summary: "The phone fetches each review and sends one of its offered answers."
parent: "chat"
sources:
  [
    "Sources/NessaFeatures/Application/WaitingDetails.swift",
    "Sources/NessaFeatures/Application/PermissionReviewReading.swift",
    "Sources/NessaFeatures/Application/QuestionAnswering.swift",
    "Sources/NessaFeatures/Domain/Work/StepsApproval.swift",
    "Sources/NessaFeatures/Domain/Work/StepsQuestion.swift",
    "Sources/NessaFeatures/Presentation/Composites/PermissionCard.swift",
    "Sources/NessaFeatures/Presentation/Work/Steps/QuestionCard.swift",
    "Sources/NessaFeatures/Domain/DecisionAnswer.swift",
    "Sources/NessaFeatures/Domain/WaitingReviews.swift",
    "Sources/NessaFeatures/Domain/AgentsGlance.swift",
    "Sources/NessaFeatures/Presentation/ViewModels/MessagesViewModel.swift",
  ]
sourceRevision: "b16483812af081b0a4ec0acc74d88df6724ee0fc"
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

`AgentsGlance` combines announcement evidence with previously read waiting reviews, since
a bounded announcement can leave older reviews out. An announcement alone is not
proof that all other chats have no waiting decisions.

An answer ends as `DecisionAnswer`: taken, or failed with the reason in plain
words. The card says Sending… and offers no second answer until one of them is
known. Once the gateway took the answer the card folds away (`NessaFoldingRows`),
still saying Sending…, and the queue of decisions moves on only then. When the reply is lost, the phone reads the conversation
again: a review that no longer waits counts as taken, since this answer landed or
another device answered first. Otherwise the card stays with an alert.

The card asks a plain question and shows exactly what would happen: the command,
the change, or the message, and every other value the agent gave by its name.
"Deny and say why" sends the refusal first; once the gateway took it, the
person's words go to the agent as an ordinary chat message.

An agent's own question waits the same way. The view lists it by key, the phone
reads it with `questions.read` through the same cache, and `questions.answer`
carries the chosen options and the person's own words. Answering a question
allows nothing. The cache and the answers being put together have Swift tests;
there is no separate TLA model on this page.
