import Foundation

/// One chat's scroll-back: the turns read before its view, and the one read under way. A pure
/// state machine (docs/state/services/chat/earlier-turns.md, model EarlierPaging.tla); its
/// owner runs the reads it asks for and hands back what they found.
///
/// - The view is the gateway's; this keeps the latest one it was given.
/// - `held` is what was read before the view. Every change to it bumps `version`, and a read's
///   answer is taken only while the version it was asked under still holds, so an answer that
///   arrives after the view moved on, or after the chat was let go, changes nothing.
/// - At most one read is under way. A gap between `held` and a view that moved on is read
///   before another page.
public struct EarlierPaging: Sendable, Equatable {
  public enum Read: Sendable, Equatable {
    /// The page before `before`, joined in front of `held` (ending at `end`).
    case page(before: NessaConversationPoint, end: NessaConversationPoint)
    /// Everything after `after` and before `before`, joined after `held`.
    case gap(after: NessaConversationPoint, before: NessaConversationPoint)
  }
  /// A read this asks its owner to run, named by `token`.
  public struct Request: Sendable, Equatable {
    public let token: Int
    public let read: Read
  }
  public enum Answer: Sendable, Equatable {
    /// The page, or a gap's pages oldest first.
    case pages([NessaEarlierPage])
    /// The gateway would not read before this point: the history the view came from is not
    /// the one it holds now. What was read is let go and the view says something is missing.
    case refused
    /// The read did not get through.
    case failed
  }

  public private(set) var view: NessaConversationView?
  public private(set) var held: EarlierTurns?
  public private(set) var version = 0
  /// The read under way, with the version it was asked under.
  public private(set) var reading: (request: Request, version: Int, gapHeld: EarlierTurns?)?
  /// The reader asked for more and no page answered it yet.
  public private(set) var wanted = false
  /// The last page read failed; asking again tries again.
  public private(set) var pageFailed = false
  /// The gateway refused to read before this view's start.
  public private(set) var unpageable = false
  /// A gap read failed while this view was the latest; read again once a new view arrives.
  private var gapFailedFor: NessaConversationView?
  private var tokens = 0

  public init() {}

  public static func == (lhs: EarlierPaging, rhs: EarlierPaging) -> Bool {
    lhs.view == rhs.view && lhs.held == rhs.held && lhs.version == rhs.version
      && lhs.reading?.request == rhs.reading?.request && lhs.reading?.version == rhs.reading?.version
      && lhs.wanted == rhs.wanted && lhs.pageFailed == rhs.pageFailed
      && lhs.unpageable == rhs.unpageable && lhs.gapFailedFor == rhs.gapFailedFor
      && lhs.tokens == rhs.tokens
  }

  /// What the reader sees: the view with what was read in front of it.
  public var shown: NessaConversationView? {
    guard let view else { return nil }
    if unpageable && view.earlier {
      var cut = view
      cut.earlier = false
      cut.truncated = true
      return cut
    }
    return EarlierTurns.shown(view, held)
  }
  /// A page is being read for the reader.
  public var loading: Bool {
    if case .page = reading?.request.read { return true }
    return false
  }

  /// A new view of the chat. What the view before drew between what was read and the new view's
  /// start is joined in at once; only what it did not draw is read.
  public mutating func viewArrived(_ next: NessaConversationView) -> Request? {
    let previous = view
    view = next
    if !next.earlier {
      unpageable = false
      if held != nil { setHeld(nil) }
      wanted = false
    }
    if !unpageable, let current = held, let gap = EarlierTurns.gap(next, current) {
      let drawn =
        previous.flatMap { previous in
          previous.messages.first.map(NessaConversationPoint.init(startOf:)) == gap.after
            ? EarlierTurns.leading(previous, before: gap.before) : nil
        }
      if let drawn {
        setHeld(EarlierTurns.withGap(gap.held, pages: [(drawn, false)], end: gap.before))
      } else if gap.held != current {
        setHeld(gap.held)
      }
    }
    return next_()
  }

  /// The reader reached the top of what is shown.
  public mutating func wantEarlier() -> Request? {
    guard let view, view.earlier, !unpageable, held.map({ $0.more || $0.lost }) ?? true else {
      return nil
    }
    wanted = true
    pageFailed = false
    // The reader asking is asking again for a stretch that failed, too.
    gapFailedFor = nil
    return next_()
  }

  /// What the read named `token` found.
  public mutating func answered(_ token: Int, _ answer: Answer) -> Request? {
    guard let reading, reading.request.token == token else { return nil }
    self.reading = nil
    // The view moved past what this was read against, or the chat was let go: asked again.
    guard reading.version == version else { return next_() }
    switch (answer, reading.request.read) {
    case (.refused, _):
      unpageable = true
      wanted = false
      setHeld(nil)
    case (.failed, .page):
      wanted = false
      pageFailed = true
    case (.failed, .gap):
      if let held { setHeld(markLost(held)) }
      gapFailedFor = view
    case (.pages(let pages), .page(_, let end)):
      wanted = false
      if let page = pages.first { setHeld(EarlierTurns.withPage(held, page, end: end)) }
    case (.pages(let pages), .gap(_, let before)):
      if let gapHeld = reading.gapHeld {
        setHeld(
          EarlierTurns.withGap(
            gapHeld, pages: pages.map { ($0.messages, $0.truncated) }, end: before))
      }
    }
    return next_()
  }

  /// The reader left the chat: it opens again at its view, so a chat scrolled far back does not
  /// lay all of that out before it shows. A read under way answers nothing.
  public mutating func readerLeft() {
    wanted = false
    pageFailed = false
    if held != nil || reading != nil { setHeld(nil) }
  }

  /// The chat was let go (closed, deleted, signed out): nothing read is kept.
  public mutating func reset() {
    let tokens = tokens
    let version = version
    self = EarlierPaging()
    self.tokens = tokens
    self.version = version + 1
  }

  private func markLost(_ held: EarlierTurns) -> EarlierTurns {
    var lost = held
    lost.lost = true
    return lost
  }

  private mutating func setHeld(_ value: EarlierTurns?) {
    held = value
    version += 1
  }

  /// The read to run now, if any: a gap before anything else, then a page the reader wants.
  private mutating func next_() -> Request? {
    guard reading == nil, !unpageable, let view, view.earlier, let first = view.messages.first
    else { return nil }
    let start = NessaConversationPoint(startOf: first)
    var read: Read?
    var gapHeld: EarlierTurns?
    if let held, let gap = EarlierTurns.gap(view, held) {
      // A stretch that failed is asked for again by the next view, not by this one.
      guard gapFailedFor != view else { return nil }
      read = .gap(after: gap.after, before: gap.before)
      gapHeld = gap.held
    } else if wanted, held?.more ?? true {
      read = .page(before: held?.messages.first.map(NessaConversationPoint.init(startOf:)) ?? start,
        end: held?.end ?? start)
    }
    guard let read else { return nil }
    tokens += 1
    let request = Request(token: tokens, read: read)
    reading = (request, version, gapHeld)
    return request
  }
}
