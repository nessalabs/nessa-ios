import Foundation
import Testing
@testable import NessaFeatures

private func attempt(
  _ id: String, from: String? = nil, number: Int? = nil, status: String,
  error: String? = nil, owed: Bool? = nil, at: Double? = nil, text: String = "",
  user: String = "Rename the route"
) -> NessaTurn {
  var turn = NessaTurn(
    executionId: id, userText: user, status: status, error: error,
    parts: text.isEmpty ? [] : [NessaPart(offset: 0, kind: "text", text: text, messageId: id)])
  turn.resumedFrom = from
  turn.resumeAttempt = number
  turn.retryOwed = owed
  turn.retryAtMs = at
  return turn
}

private let now = Date(timeIntervalSince1970: 1_000)

struct RetryFoldTests {
  @Test func firstTryReadsAsItAlwaysHas() {
    let turns = [attempt("a", status: "failed", error: "boom")]
    let fold = RetryFold(turns, serverNowMs: nil, receivedAt: now)
    #expect(fold.turns == turns)
    #expect(fold.captions.isEmpty)
    #expect(fold.current["a"] == "a")
  }

  @Test func owedFailureWaitsWithoutAFailedLine() {
    let fold = RetryFold(
      [attempt("a", status: "failed", error: "overloaded", owed: true, at: 15_000)],
      serverNowMs: 10_000, receivedAt: now)
    #expect(fold.turns.count == 1)
    #expect(fold.turns[0].error == nil)
    let caption = fold.captions["a"]
    #expect(caption?.phase == .waiting && caption?.tries == 2)
    #expect(caption?.text(now: now) == "Retrying in 5 s · try 2")
    #expect(caption?.text(now: now.addingTimeInterval(6)) == "Retrying soon · try 2")
    #expect(caption?.errors == ["overloaded"])
  }

  @Test func chainIsOneMessageUnderItsFirstTry() {
    let turns = [
      attempt("a", status: "failed", error: "overloaded", text: "Look"),
      attempt("b", from: "a", number: 1, status: "running", text: "ing", user: "notice"),
      attempt("z", status: "completed", text: "other"),
    ]
    let fold = RetryFold(turns, serverNowMs: nil, receivedAt: now)
    #expect(fold.turns.map(\.executionId) == ["a", "z"])
    #expect(fold.turns[0].userText == "Rename the route")
    #expect(fold.turns[0].bubbles == ["Look", "ing"])
    #expect(fold.turns[0].status == "running" && fold.turns[0].error == nil)
    #expect(fold.captions["a"]?.text(now: now) == "Retrying · try 2")
    #expect(fold.current["a"] == "b")
    #expect(fold.row["b"] == "a" && fold.row["a"] == "a" && fold.row["z"] == "z")
    #expect(fold.captions["z"] == nil)
  }

  @Test func endings() {
    func ending(_ status: String, tries: Int) -> String? {
      var turns = [attempt("t0", status: "failed", error: "e")]
      for index in 1..<tries {
        turns.append(
          attempt(
            "t\(index)", from: "t\(index - 1)", number: index,
            status: index == tries - 1 ? status : "failed", error: "e"))
      }
      return RetryFold(turns, serverNowMs: nil, receivedAt: now).captions["t0"]?.text(now: now)
    }
    #expect(ending("completed", tries: 2) == "Retried 1 time")
    #expect(ending("completed", tries: 4) == "Retried 3 times")
    #expect(ending("failed", tries: 4) == "Failed after 4 tries")
    #expect(ending("cancelled", tries: 3) == "Retried 2 times")
  }

  @Test func viewListingPartOfAChainStillCounts() {
    let fold = RetryFold(
      [attempt("c", from: "b", number: 2, status: "completed", text: "done")],
      serverNowMs: nil, receivedAt: now)
    #expect(fold.turns.map(\.executionId) == ["c"])
    #expect(fold.captions["c"]?.text(now: now) == "Retried 2 times")
  }

  @Test func eachReasonOnce() {
    let fold = RetryFold(
      [
        attempt("a", status: "failed", error: "overloaded"),
        attempt("b", from: "a", number: 1, status: "failed", error: "overloaded"),
        attempt("c", from: "b", number: 2, status: "failed", error: "connection lost"),
      ], serverNowMs: nil, receivedAt: now)
    #expect(fold.captions["a"]?.errors == ["overloaded", "connection lost"])
    #expect(fold.turns[0].error == "connection lost")
  }

  /// Every chain of up to four tries with every ending: one message per chain, a failure is
  /// never shown while a retry is owed, and the row keeps its first try's identity.
  @Test func everyChainFoldsToOneMessage() {
    let statuses = ["completed", "failed", "running", "queued", "cancelled"]
    for length in 1...4 {
      for status in statuses {
        for owed in [false, true] where !(owed && status != "failed") {
          var turns = [attempt("x0", status: length == 1 ? status : "failed", error: "e")]
          for index in 1..<length {
            turns.append(
              attempt(
                "x\(index)", from: "x\(index - 1)", number: index,
                status: index == length - 1 ? status : "failed", error: "e"))
          }
          if owed { turns[length - 1].retryOwed = true }
          let fold = RetryFold(turns, serverNowMs: nil, receivedAt: now)
          #expect(fold.turns.count == 1)
          #expect(fold.turns[0].executionId == "x0")
          #expect(fold.current["x0"] == "x\(length - 1)")
          if owed {
            #expect(fold.turns[0].error == nil)
            #expect(fold.captions["x0"]?.phase == .waiting)
          }
          if length == 1 && !owed { #expect(fold.captions["x0"] == nil) }
        }
      }
    }
  }
}

struct RetryFoldIdentityTests {
  /// A reply keeps its name whether its try is shown alone or folded behind an earlier try
  /// read later, so reactions and reply links stay on it.
  @Test func repliesKeepTheirTrysName() {
    let alone = [attempt("b", from: "a", number: 1, status: "completed", text: "done")]
    let folded = [
      attempt("a", status: "failed", error: "e", text: "half"),
      attempt("b", from: "a", number: 1, status: "completed", text: "done"),
    ]
    func ids(_ turns: [NessaTurn]) -> Set<String> {
      let fold = RetryFold(turns, serverNowMs: nil, receivedAt: now)
      return Set(
        ConversationReplies(turns: fold.turns, targets: [:], agentName: "A").messages
          .filter { !$0.outgoing }.map(\.id))
    }
    #expect(ids(alone) == ["b:0"])
    #expect(ids(folded) == ["a:0", "b:0"])
  }

  /// A bubble read further back gains the parts before it and keeps answering to every name
  /// it was saved under; a folded row answers to each of its tries.
  @Test func savedNamesFindTheirMessageAsMoreIsRead() {
    func part(_ offset: Int, _ text: String) -> NessaPart {
      NessaPart(offset: offset, kind: "text", text: text, messageId: "m")
    }
    let late = NessaTurn(
      executionId: "t", userText: "", status: "completed", parts: [part(4, "lo")])
    var early = late
    early.parts = [part(2, "hel"), part(4, "lo")]
    let anchor = try! #require(late.displayBubbles.first).id
    #expect(anchor == "t:4")
    let reply = NessaTurn(
      executionId: "r", userText: MessageReply(id: anchor, author: "A", text: "lo")
        .contextualizing("why"), status: "completed", parts: [])
    for turns in [[late, reply], [early, reply]] {
      let replies = ConversationReplies(turns: turns, targets: ["r": anchor], agentName: "A")
      let target = try! #require(replies.message(anchor))
      #expect(target.anchors.contains(anchor) && target.summary == turns[0].bubbles[0])
      #expect(replies.parent(of: try! #require(replies.message("r:user")))?.id == target.id)
      #expect(replies.count(for: anchor) == 1)
    }

    // The person's message and a reply sent as a later try are found under the first try's row.
    let a = attempt("a", status: "failed", error: "e", text: "half")
    let b = attempt("b", from: "a", number: 1, status: "completed", text: "done")
    let answer = NessaTurn(
      executionId: "q", userText: MessageReply(id: "b:user", author: "You", text: "x")
        .contextualizing("ok"), status: "completed", parts: [])
    for turns in [[b, answer], [a, b, answer]] {
      let fold = RetryFold(turns, serverNowMs: nil, receivedAt: now)
      let replies = ConversationReplies(
        turns: fold.turns, targets: ["q": "b:user"], agentName: "A")
      let person = try! #require(replies.message("b:user"))
      #expect(person.anchors.contains("b:user") && person.summary == "Rename the route")
      #expect(replies.parent(of: try! #require(replies.message("q:user")))?.id == person.id)
      #expect(fold.turns[0].executions.contains("b"))
    }
  }
}

struct ThreadStartTests {
  @Test
  func aPageWithNothingToDrawIsToldApart() {
    let turns = ["t1", "t2", "t3"].map {
      NessaTurn(executionId: $0, userText: "", status: "completed", error: nil, parts: [])
    }
    let old = NessaConversationPoint(executionId: "t3")
    #expect(!ThreadStart.drewBefore(old, in: turns) { _ in false })
    #expect(ThreadStart.drewBefore(old, in: turns) { $0.id == "t2" })
    #expect(!ThreadStart.drewBefore(old, in: turns) { $0.id == "t3" })
  }
  @Test
  func theStartOfATurnIsDrawnOnlyWhenItSaysSomething() {
    let part = { (index: Int, kind: String) in
      NessaPart(offset: index, kind: kind, text: kind == "text" ? "words" : "", messageId: nil)
    }
    let drew = { (user: String, first: String, at: NessaPartPosition) in
      let turn = NessaTurn(
        executionId: "t1", userText: user, status: "completed", error: nil,
        parts: [part(0, first), part(1, "tool"), part(2, "text")])
      return ThreadStart.drewBefore(.init(executionId: "t1", at: at), in: [turn]) { _ in true }
    }
    #expect(!drew("", "tool", .init(part: 2, byte: 0)))
    #expect(drew("", "text", .init(part: 2, byte: 0)))
    #expect(drew("asked", "tool", .init(part: 2, byte: 0)))
    #expect(drew("", "tool", .init(part: 2, byte: 3)))
  }
  @Test func pageAboveIsSeenEvenInsideTheFirstTurn() {
    let turns = [NessaTurn(executionId: "t1", userText: "", status: "completed", parts: []),
      NessaTurn(executionId: "t2", userText: "", status: "completed", parts: [])]
    let partway = NessaConversationPoint(executionId: "t2", at: .init(part: 1, byte: 3))
    #expect(ThreadStart.prepended(old: partway, new: .init(executionId: "t2"), in: turns))
    #expect(
      ThreadStart.prepended(
        old: partway, new: .init(executionId: "t2", at: .init(part: 0, byte: 9)), in: turns))
    #expect(ThreadStart.prepended(old: .init(executionId: "t2"), new: .init(executionId: "t1"), in: turns))
    // A view that moved on dropped its first turn: nothing was put above.
    #expect(!ThreadStart.prepended(old: .init(executionId: "t0"), new: .init(executionId: "t1"), in: turns))
    #expect(!ThreadStart.prepended(old: .init(executionId: "t2"), new: partway, in: turns))
  }
}
