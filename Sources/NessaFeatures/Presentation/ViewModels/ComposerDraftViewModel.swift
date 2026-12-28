import Observation
import Foundation

/// A completion owns the captured revision, never whatever happens to be typed later.
@Observable
@MainActor final class ComposerDraftViewModel {
  struct Attempt: Sendable {
    let identity: MessageCommandIdentity
    let revision: UInt64
    let scope: Int
    let text: String
    let attachments: [DraftAttachment]
    let reply: MessageReply?
  }
  var text = "" {
    didSet {
      if text != oldValue {
        revision &+= 1
        keep()
      }
    }
  }
  var attachments: [DraftAttachment] = [] {
    didSet {
      if attachments != oldValue {
        revision &+= 1
        keep()
      }
    }
  }
  var reply: MessageReply? { didSet { if reply != oldValue { revision &+= 1 } } }
  @ObservationIgnored private var revision: UInt64 = 0
  @ObservationIgnored private var owned: [String: (revision: UInt64, scope: Int)] = [:]
  @ObservationIgnored private var active: Set<String> = []
  @ObservationIgnored private var home: (shelf: DraftShelf, id: String)?
  /// Takes up the draft `shelf` holds for `id` and keeps it there from now on. Anything already
  /// typed here stays, unless another composer has changed the same draft since.
  func live(on shelf: DraftShelf, as id: String) {
    let kept = shelf.draft(id)
    if home?.shelf === shelf, home?.id == id {
      if text != kept.text { text = kept.text }
      if attachments != kept.attachments { attachments = kept.attachments }
      return
    }
    home = nil
    if text.isEmpty && attachments.isEmpty {
      text = kept.text
      attachments = kept.attachments
    }
    home = (shelf, id)
    keep()
  }
  private func keep() {
    home?.shelf.keep(.init(text: text, attachments: attachments), for: home?.id ?? "")
  }
  func begin(scope: Int) -> Attempt {
    let identity = MessageCommandIdentity()
    owned[identity.requestID] = (revision, scope)
    active.insert(identity.requestID)
    return Attempt(
      identity: identity, revision: revision, scope: scope,
      text: text, attachments: attachments, reply: reply)
  }
  func finished(_ requestID: String, keepPending: Bool) {
    active.remove(requestID)
    if !keepPending { owned.removeValue(forKey: requestID) }
  }
  func retainPending(_ ids: Set<String>) {
    owned = owned.filter { ids.contains($0.key) || active.contains($0.key) }
  }
  func accept(_ identities: Set<String>, scope: Int) {
    for id in identities {
      guard let original = owned.removeValue(forKey: id) else { continue }
      guard original.scope == scope, original.revision == revision else { continue }
      text = ""
      attachments = []
    }
  }
}
