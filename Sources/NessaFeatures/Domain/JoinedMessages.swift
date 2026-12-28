extension NessaTurn {
  /// Whether the person's side of the turn holds anything.
  var hasPersonContent: Bool {
    !userText.isEmpty || !(attachments ?? []).isEmpty || !(files ?? []).isEmpty
      || !(uploads ?? []).isEmpty
  }

  /// `turns` with each message that joined a running turn held by that turn, since the turn's
  /// one reply answers both. One whose turn is not listed stays where it is. `row` names the
  /// listed turn each try is shown in, and is given the messages that joined.
  static func gatheringJoined(_ turns: [NessaTurn], row: inout [String: String]) -> [NessaTurn] {
    let joins = turns.filter(\.joinsAnother)
    guard !joins.isEmpty else { return turns }
    let hosts = Set(turns.lazy.filter { !$0.joinsAnother }.map(\.id))
    var joined: [String: [NessaTurn]] = [:]
    for message in joins {
      guard let host = message.steeringTarget.flatMap({ row[$0] }), hosts.contains(host)
      else { continue }
      joined[host, default: []].append(message)
      row[message.id] = host
    }
    return turns.compactMap { turn in
      if turn.joinsAnother, row[turn.id] != turn.id { return nil }
      var turn = turn
      turn.joined = joined[turn.id] ?? []
      return turn
    }
  }

  private var joinsAnother: Bool {
    status == "injected" && error == nil && tries == nil && steeringTarget != nil
      && steeringOffset != nil
  }
}
