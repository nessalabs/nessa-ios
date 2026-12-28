import Foundation
import Testing
@testable import NessaFeatures

/// A chat's whole history, and the gateway's pieces of it: a view of the newest stretch, and
/// pages read before a point. Cut points fall anywhere a gateway may cut: a turn's start, just
/// after the person's message, or partway through a part's text (multi-byte text included).
private struct History {
  struct Turn {
    let id: String
    let user: String
    let parts: [String]
  }
  var turns: [Turn] = []

  /// Global order of points: turn, then start before any place in it, then part and byte.
  func key(_ point: NessaConversationPoint) -> [Int] {
    let index = turns.firstIndex { $0.id == point.executionId }!
    guard let at = point.at else { return [index, -1, 0] }
    return [index, at.part, at.byte]
  }
  func less(_ a: NessaConversationPoint, _ b: NessaConversationPoint) -> Bool {
    key(a).lexicographicallyPrecedes(key(b))
  }
  var origin: NessaConversationPoint { .init(executionId: turns[0].id) }

  /// Every place a gateway may cut, oldest first.
  var points: [NessaConversationPoint] {
    turns.flatMap { turn -> [NessaConversationPoint] in
      var result = [NessaConversationPoint(executionId: turn.id)]
      result.append(.init(executionId: turn.id, at: .init(part: 0, byte: 0)))
      for (index, text) in turn.parts.enumerated() {
        var byte = 0
        for character in text {
          if byte > 0 {
            result.append(.init(executionId: turn.id, at: .init(part: index, byte: byte)))
          } else if index > 0 {
            result.append(.init(executionId: turn.id, at: .init(part: index, byte: 0)))
          }
          byte += character.utf8.count
        }
      }
      return result
    }
  }

  /// The turns between `from` and `to` (nil: the end), as a gateway lists them.
  func slice(from: NessaConversationPoint, to: NessaConversationPoint?) -> [NessaTurn] {
    let first = key(from)[0]
    let last = to.map { key($0)[0] } ?? turns.count - 1
    var result: [NessaTurn] = []
    for index in first...last {
      let turn = turns[index]
      let lo = index == first ? from.at : nil
      let hi = index == last ? to : nil
      if let hi, hi.at == nil { continue }
      var parts: [NessaPart] = []
      for (p, text) in turn.parts.enumerated() {
        var bytes = Array(text.utf8)
        var startByte = 0
        if let lo { if p < lo.part { continue }; if p == lo.part { startByte = lo.byte } }
        if let at = hi?.at {
          if p > at.part { continue }
          if p == at.part { bytes = Array(bytes[..<at.byte]) }
        }
        guard startByte < bytes.count else { continue }
        parts.append(
          NessaPart(
            offset: p, kind: "text", text: String(decoding: bytes[startByte...], as: UTF8.self),
            messageId: "m\(index)"))
      }
      var piece = NessaTurn(
        executionId: turn.id, userText: lo == nil ? turn.user : "", status: "completed",
        error: nil, parts: parts)
      piece.startsAt = lo
      result.append(piece)
    }
    return result
  }

  func view(from start: NessaConversationPoint) -> NessaConversationView {
    var view = NessaConversationView(
      conversationId: "c", messages: slice(from: start, to: nil), permissions: [],
      truncated: false, interactionViewError: nil, runtime: nil, earlier: start != origin)
    view.serverNowMs = 1
    return view
  }

  /// `sessions.getEarlier`: at most `size` cut points' worth before `before`.
  func page(before: NessaConversationPoint, after: NessaConversationPoint?, size: Int)
    -> NessaEarlierPage
  {
    let all = points
    let end = all.firstIndex(of: before)!
    let floor = after.flatMap { all.firstIndex(of: $0) } ?? 0
    let start = max(floor, end - size)
    return NessaEarlierPage(
      conversationId: "c", messages: slice(from: all[start], to: before), more: start > floor,
      truncated: false)
  }
}

private struct Generator {
  var state: UInt64
  mutating func next(_ bound: Int) -> Int {
    state = state &* 6364136223846793005 &+ 1442695040888963407
    return Int((state >> 33) % UInt64(bound))
  }
}

private func words(_ random: inout Generator) -> String {
  let pieces = ["a", "bé", "ç", "日本", "🙂", "word ", "x"]
  return (0..<(1 + random.next(4))).map { _ in pieces[random.next(pieces.count)] }.joined()
}

private func newTurn(_ index: Int, _ random: inout Generator) -> History.Turn {
  History.Turn(
    id: "t\(index)", user: "ask \(index)",
    parts: (0..<(1 + random.next(3))).map { _ in words(&random) })
}

/// What the reader sees, said as the history it should be: each turn's id, whether it starts
/// partway, its message and its parts' text joined.
private func reading(_ turns: [NessaTurn]) -> [String] {
  turns.map { turn in
    "\(turn.executionId)|\(turn.startsAt.map { "\($0.part):\($0.byte)" } ?? "-")|\(turn.userText)|"
      + turn.parts.map(\.text).joined()
  }
}

struct EarlierPagingTests {
  /// Random runs: the chat grows and its view moves on, the reader scrolls back, and answers
  /// arrive late, fail or are refused. Whatever happens, the reader sees one stretch of the
  /// history, in order, with nothing doubled or missing, unless the view says so; and once
  /// reads get through, scrolling back reaches the first turn.
  @Test(arguments: 0..<400)
  func readerSeesOneUnbrokenStretch(seed: Int) throws {
    var random = Generator(state: UInt64(seed) &+ 99)
    var history = History()
    for index in 0..<(2 + random.next(6)) { history.turns.append(newTurn(index, &random)) }
    var paging = EarlierPaging()
    let points = history.points
    var start = points[min(points.count - 1, 2 + random.next(max(1, points.count - 2)))]
    var pending: [EarlierPaging.Request] = []
    var stale: [EarlierPaging.Request] = []
    let size = 1 + random.next(6)

    func take(_ request: EarlierPaging.Request?) {
      if let request {
        #expect(pending.isEmpty, "two reads at once")
        pending.append(request)
      }
    }
    func answer(_ request: EarlierPaging.Request) -> EarlierPaging.Answer {
      switch request.read {
      case .page(let before, _):
        return .pages([history.page(before: before, after: nil, size: size)])
      case .gap(let after, let before):
        var pages: [NessaEarlierPage] = []
        var point = before
        while true {
          let page = history.page(before: point, after: after, size: size)
          pages.insert(page, at: 0)
          guard page.more, let first = page.messages.first else { break }
          point = NessaConversationPoint(startOf: first)
        }
        return .pages(pages)
      }
    }
    func check() {
      // While a gap between what was read and a view that moved on is being read, the two do
      // not meet yet; the check is for when they do.
      if let held = paging.held, let view = paging.view, EarlierTurns.gap(view, held) != nil {
        // A hole nobody is reading is said.
        if paging.reading == nil { #expect(paging.shown?.truncated == true, "seed \(seed)") }
        return
      }
      guard let shown = paging.shown, !shown.truncated, let first = shown.messages.first else {
        return
      }
      let from = NessaConversationPoint(startOf: first)
      #expect(
        reading(shown.messages) == reading(history.slice(from: from, to: nil)),
        "seed \(seed)")
      #expect(shown.earlier == (from != history.origin), "seed \(seed)")
    }

    take(paging.viewArrived(history.view(from: start)))
    for _ in 0..<40 {
      switch random.next(10) {
      case 0, 1:
        // The agent answers: a turn is added and the view's start may move on.
        history.turns.append(newTurn(history.turns.count, &random))
        let all = history.points
        let index = all.firstIndex(of: start)!
        start = all[min(all.count - 1, index + random.next(6))]
        take(paging.viewArrived(history.view(from: start)))
      case 2, 3:
        take(paging.wantEarlier())
      case 4, 5:
        if let request = pending.popLast() { take(paging.answered(request.token, answer(request))) }
      case 6:
        if let request = pending.popLast() { take(paging.answered(request.token, .failed)) }
      case 7:
        // An answer held back until after the next view: it may have gone stale.
        if let request = pending.popLast() {
          stale.append(request)
          history.turns.append(newTurn(history.turns.count, &random))
          let all = history.points
          start = all[min(all.count - 1, all.firstIndex(of: start)! + 1 + random.next(4))]
          take(paging.viewArrived(history.view(from: start)))
          take(paging.answered(request.token, answer(request)))
        }
      case 8:
        paging.readerLeft()
        #expect(paging.shown == paging.view || paging.unpageable, "seed \(seed)")
      default:
        // An answer to a read that is no longer asked for changes nothing.
        if let old = stale.last {
          let before = paging
          take(paging.answered(old.token, answer(old)))
          #expect(paging == before)
        }
      }
      check()
    }
    // Reads now get through: scrolling back reaches the first turn.
    for _ in 0..<500 {
      if let request = pending.popLast() {
        take(paging.answered(request.token, answer(request)))
      } else if paging.shown?.earlier == true || paging.shown?.truncated == true {
        // A failed gap is read again by the next view.
        take(paging.wantEarlier() ?? paging.viewArrived(history.view(from: start)))
      } else {
        break
      }
      check()
    }
    let shown = try #require(paging.shown)
    #expect(!shown.earlier && !shown.truncated, "seed \(seed)")
    #expect(reading(shown.messages) == reading(history.slice(from: history.origin, to: nil)))
  }

  @Test func refusedReadSaysSomethingIsMissingUntilTheViewListsEverything() throws {
    var history = History()
    var random = Generator(state: 7)
    for index in 0..<4 { history.turns.append(newTurn(index, &random)) }
    var paging = EarlierPaging()
    #expect(paging.viewArrived(history.view(from: .init(executionId: "t2"))) == nil)
    let asked = paging.wantEarlier()
    let request = try #require(asked)
    #expect(paging.loading)
    #expect(paging.answered(request.token, .refused) == nil)
    let shown = try #require(paging.shown)
    #expect(!shown.earlier && shown.truncated)
    #expect(paging.wantEarlier() == nil)
    _ = paging.viewArrived(history.view(from: history.origin))
    #expect(paging.shown?.truncated == false)
  }

  @Test func failedPageCanBeAskedForAgain() throws {
    var history = History()
    var random = Generator(state: 3)
    for index in 0..<3 { history.turns.append(newTurn(index, &random)) }
    var paging = EarlierPaging()
    _ = paging.viewArrived(history.view(from: .init(executionId: "t1")))
    let asked = paging.wantEarlier()
    let first = try #require(asked)
    _ = paging.answered(first.token, .failed)
    #expect(paging.pageFailed && !paging.loading)
    let askedAgain = paging.wantEarlier()
    let again = try #require(askedAgain)
    #expect(again.read == first.read && again.token != first.token)
  }

  @Test func leavingTheChatOpensItAgainAtItsView() throws {
    var history = History()
    var random = Generator(state: 5)
    for index in 0..<4 { history.turns.append(newTurn(index, &random)) }
    let view = history.view(from: .init(executionId: "t3"))
    var paging = EarlierPaging()
    _ = paging.viewArrived(view)
    func page(_ request: EarlierPaging.Request) -> EarlierPaging.Answer {
      guard case .page(let before, _) = request.read else { return .failed }
      return .pages([history.page(before: before, after: nil, size: 3)])
    }
    let firstAsked = paging.wantEarlier()
    let first = try #require(firstAsked)
    _ = paging.answered(first.token, page(first))
    #expect(paging.held != nil)
    let secondAsked = paging.wantEarlier()
    let second = try #require(secondAsked)
    paging.readerLeft()
    #expect(paging.shown == view)
    // The page still under way when the reader left is not put back.
    #expect(paging.answered(second.token, page(second)) == nil)
    #expect(paging.shown == view)
    let againAsked = paging.wantEarlier()
    let again = try #require(againAsked)
    #expect(again.read == first.read)
  }

  @Test func letGoDropsWhatWasReadAndLateAnswers() throws {
    var history = History()
    var random = Generator(state: 5)
    for index in 0..<3 { history.turns.append(newTurn(index, &random)) }
    var paging = EarlierPaging()
    _ = paging.viewArrived(history.view(from: .init(executionId: "t1")))
    let asked = paging.wantEarlier()
    let request = try #require(asked)
    paging.reset()
    let page = history.page(before: .init(executionId: "t1"), after: nil, size: 50)
    #expect(paging.answered(request.token, .pages([page])) == nil)
    #expect(paging.shown == nil && paging.held == nil)
  }

  @Test func seamJoinsASplitPartIntoOne() {
    var older = NessaTurn(
      executionId: "t", userText: "hi", status: "completed", error: nil,
      parts: [NessaPart(offset: 0, kind: "text", text: "Hel", messageId: "m")])
    older.startsAt = nil
    var newer = NessaTurn(
      executionId: "t", userText: "", status: "failed", error: "x",
      parts: [
        NessaPart(offset: 0, kind: "text", text: "lo", messageId: "m"),
        NessaPart(offset: 1, kind: "text", text: "!", messageId: "m"),
      ])
    newer.startsAt = NessaPartPosition(part: 0, byte: 3)
    let joined = EarlierTurns.joined([older], [newer])
    #expect(joined.count == 1)
    #expect(joined[0].parts.map(\.text) == ["Hello", "!"])
    #expect(joined[0].userText == "hi" && joined[0].startsAt == nil)
    #expect(joined[0].status == "failed" && joined[0].error == "x")
  }
}

struct EarlierHistoryFakeTests {
  @Test(arguments: 0..<50)
  func piecesJoinBackWhole(seed: Int) {
    var random = Generator(state: UInt64(seed) &+ 5)
    var history = History()
    for index in 0..<4 { history.turns.append(newTurn(index, &random)) }
    let points = history.points
    for _ in 0..<30 {
      var cuts = (0..<3).map { _ in random.next(points.count) }.sorted()
      cuts[0] = min(cuts[0], cuts[1])
      let (a, b) = (points[cuts[0]], points[cuts[1]])
      let joined = EarlierTurns.joined(history.slice(from: a, to: b), history.slice(from: b, to: nil))
      #expect(reading(joined) == reading(history.slice(from: a, to: nil)), "\(a) \(b)")
      let view = history.view(from: a)
      if let lead = EarlierTurns.leading(view, before: b) {
        #expect(reading(lead) == reading(history.slice(from: a, to: b)), "lead \(a) \(b)")
      }
    }
  }
}
