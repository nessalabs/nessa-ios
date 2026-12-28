import Foundation
import NessaWorkCard

extension WorkCard.Row {
  /// What a chat at work says about itself: the step its agent is on, and since when.
  mutating func take(_ view: NessaConversationView, now: Date = .now) {
    agent = view.run?.agent ?? view.runtime?.agent ?? agent
    guard state == .working, let turn = view.messages.last(where: { $0.status == "running" })
    else { return }
    let tools = turn.tools ?? []
    if let step = ChatStep.steps(tools, ended: false).last { words = step.words }
    // The computer's clock may differ from the phone's, which counts the time shown.
    if let began = tools.compactMap(\.startedAtMs).min(), let read = view.serverNowMs {
      let start = now.addingTimeInterval((began - read) / 1000)
      // A slower answer reads as a slightly earlier start, and each new start restarts the clock.
      if since.map({ start < $0 - 1 }) ?? true { since = start }
    }
  }

  /// How its last turn went; false where that is nothing to tell.
  mutating func end(_ view: NessaConversationView?) -> Bool {
    since = nil
    state = .finished
    words = "Finished"
    guard let turn = view?.latestTurn else { return true }
    guard let failed = turn.outcome else { return false }
    if failed {
      state = .failed
      words = "Didn’t finish"
    }
    return true
  }

  /// What it changed in the project's files so far.
  mutating func take(_ changes: ChangeList) {
    guard state == .finished, changes.count > 0 else { return }
    words = "Finished, \(changes.count) \(changes.count == 1 ? "file" : "files") changed"
    additions = changes.additions
    deletions = changes.deletions
  }
}

extension NessaConversationView {
  /// The last turn of its own. A message sent into a running one ends as part of that one and
  /// says nothing about how it went.
  var latestTurn: NessaTurn? { messages.last { $0.status != "injected" } }
}

extension NessaTurn {
  /// Whether an ended turn failed. Nil where there is nothing to tell: it goes on, the person
  /// stopped it, or the computer tries it again by itself.
  var outcome: Bool? {
    if awaitsReply || retryOwed == true || status == "cancelled" { return nil }
    // `unresolved`: the computer stopped in the middle of it.
    return status == "failed" || status == "unresolved" || error != nil
  }
}
