import Foundation

/// Where a retried message's tries stand, as the line above it says.
public struct RetryCaption: Sendable, Equatable {
  public enum Phase: Sendable, Equatable { case waiting, running, recovered, failed, stopped }
  public let phase: Phase
  /// `waiting`: the try the gateway sends next. `running`: the try now running. Otherwise: how
  /// many tries were made.
  public let tries: Int
  /// `waiting` only: when the next try is due, on this phone's clock.
  public let at: Date?
  /// Each different reason a try failed, once, oldest first.
  public let errors: [String]

  /// The caption's words at `now`.
  public func text(now: Date) -> String {
    switch phase {
    case .waiting:
      guard let at, at > now else { return "Retrying soon · try \(tries)" }
      let seconds = Int(at.timeIntervalSince(now).rounded(.up))
      let wait = seconds < 60 ? "\(seconds) s" : "\(Int((Double(seconds) / 60).rounded(.up))) min"
      return "Retrying in \(wait) · try \(tries)"
    case .running: return "Retrying · try \(tries)"
    case .recovered, .stopped: return tries == 2 ? "Retried 1 time" : "Retried \(tries - 1) times"
    case .failed: return "Failed after \(tries) tries"
    }
  }
}

/// The turns the gateway sent again for the person, folded into one message each. The gateway
/// owns every fact read here: which turn carries on which (`resumedFrom`), how many tries came
/// before one (`resumeAttempt`), whether an ended turn will be sent again (`retryOwed`), and
/// when (`retryAtMs`). Only a chain's newest try is read for where it stands, so a view that
/// lists only part of a chain still reads right.
public struct RetryFold: Sendable, Equatable {
  /// One turn per chain, under its first listed try's identity, so the row stays put as tries
  /// come and go: the person's message from the first try, every try's parts in order, and
  /// the newest try's status. A failure the gateway will retry is not shown as one. A message
  /// that joined a running turn is held by that turn.
  public let turns: [NessaTurn]
  /// The line above a folded turn, by its identity. None for a first try nobody will retry.
  public let captions: [String: RetryCaption]
  /// The try a folded turn stands for now (Stop stops it), by the folded turn's identity.
  public let current: [String: String]
  /// The turn each try, or message that joined a turn, is shown in, by its own identity. Anything keyed by a
  /// try's execution (a permission, a review) finds its row through this.
  public let row: [String: String]

  /// `serverNowMs` and `receivedAt` move the gateway's due time onto this phone's clock.
  public init(_ turns: [NessaTurn], serverNowMs: Double?, receivedAt: Date) {
    var folded: [NessaTurn] = []
    var captions: [String: RetryCaption] = [:]
    var current: [String: String] = [:]
    var row: [String: String] = [:]
    for chain in Self.chains(turns) {
      guard let first = chain.first, let latest = chain.last else { continue }
      let due = latest.retryAtMs.flatMap { at in
        serverNowMs.map { receivedAt.addingTimeInterval((at - $0) / 1000) }
      }
      if let caption = Self.caption(chain, at: due) { captions[first.executionId] = caption }
      current[first.executionId] = latest.executionId
      for attempt in chain { row[attempt.executionId] = first.executionId }
      guard chain.count > 1 || latest.retryOwed == true else {
        folded.append(first)
        continue
      }
      var turn = first
      // Each try's parts keep their order, after the tries before it, and stay named by their
      // own try and offset, so folding more tries in front never renames them.
      turn.parts = chain.flatMap { attempt in
        attempt.parts.sorted { $0.offset < $1.offset }.map {
          var part = $0
          part.execution = attempt.executionId
          return part
        }
      }
      let calls = chain.flatMap { $0.tools ?? [] }
      turn.tools = calls.isEmpty ? nil : calls
      turn.tries = chain.map(\.executionId)
      turn.status = latest.status
      // A try the gateway will send again has not ended for the person: its failure is said
      // once, in the caption, until no retry waits.
      turn.error = latest.retryOwed == true ? nil : latest.error
      turn.retryOwed = latest.retryOwed
      turn.retryAtMs = latest.retryAtMs
      turn.resumeAttempt = latest.resumeAttempt
      folded.append(turn)
    }
    self.turns = NessaTurn.gatheringJoined(folded, row: &row)
    self.captions = captions
    self.current = current
    self.row = row
  }

  /// The turns in order, each chain gathered at its first listed try: a turn that carries on
  /// one listed before it joins that turn's chain. A turn whose predecessor is not listed (the
  /// view starts partway) starts its own.
  public static func chains(_ turns: [NessaTurn]) -> [[NessaTurn]] {
    var chains: [[NessaTurn]] = []
    var chainOf: [String: Int] = [:]
    for turn in turns {
      if let from = turn.resumedFrom, let index = chainOf[from] {
        chains[index].append(turn)
        chainOf[turn.executionId] = index
      } else {
        chainOf[turn.executionId] = chains.count
        chains.append([turn])
      }
    }
    return chains
  }

  /// The caption for one chain, or none when nothing was retried and nothing will be.
  public static func caption(_ chain: [NessaTurn], at due: Date?) -> RetryCaption? {
    guard let latest = chain.last else { return nil }
    var errors: [String] = []
    for attempt in chain where attempt.status == "failed" {
      if let error = attempt.error, !error.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
        !errors.contains(error)
      {
        errors.append(error)
      }
    }
    // The newest try's own number, not how many tries the view lists.
    let tries = (latest.resumeAttempt ?? 0) + 1
    if latest.retryOwed == true {
      return RetryCaption(phase: .waiting, tries: tries + 1, at: due, errors: errors)
    }
    if tries == 1 { return nil }
    let phase: RetryCaption.Phase =
      switch latest.status {
      case "queued", "running": .running
      case "completed", "injected": .recovered
      case "failed": .failed
      default: .stopped
      }
    return RetryCaption(phase: phase, tries: tries, at: nil, errors: errors)
  }
}
