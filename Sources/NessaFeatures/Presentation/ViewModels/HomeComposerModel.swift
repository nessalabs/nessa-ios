import Foundation

/// The Home composer's draft and the decision of which computer a new chat goes to.
///
/// With several computers and no clear default, starting a chat asks first: the draft stays in
/// the composer until a computer is chosen, so cancelling loses nothing. A chosen computer
/// that has no live connection disables starting; it never falls back to another Mac. The
/// last-used computer is remembered only once a chat has actually been made there.
@Observable
@MainActor final class HomeComposerModel {
  /// What the person asked for when no computer was clear.
  enum Request: Equatable {
    /// Send the composer's message in a new chat.
    case send(HomeFirstMessage)
    /// Open a new, empty chat.
    case compose
  }

  /// What a resolved request opens.
  enum Opened {
    /// A chat already started with the first message, to open at once.
    case chat(GatewayItemID)
    /// A computer to make an empty chat on (see `create(at:)`).
    case compose(GatewaysViewModel.Destination)
  }

  @ObservationIgnored let gateways: GatewaysViewModel
  @ObservationIgnored let outgoing: OutgoingMessagesViewModel
  var draft = ""
  var attachments: [DraftAttachment] = []
  /// The computer picked in the chooser chip, overriding the default while it is present.
  var picked: GatewayID?
  /// A request waiting for the person to choose a computer.
  private(set) var pending: Request?

  init(gateways: GatewaysViewModel, outgoing: OutgoingMessagesViewModel) {
    self.gateways = gateways
    self.outgoing = outgoing
  }

  /// The computer the chooser shows: the picked one while present, else the default; `nil`
  /// with fewer than two computers (no chooser) or when the person must pick.
  var selectedTarget: GatewayID? {
    guard gateways.showsComputerSwitcher else { return nil }
    if let picked, gateways.computers.contains(where: { $0.gatewayID == picked }) {
      return picked
    }
    return gateways.defaultNewChatGatewayID
  }

  var resolution: GatewaysViewModel.NewChatResolution {
    gateways.resolveNewChat(on: selectedTarget)
  }

  /// Where a new chat would go now, when that is decided and live.
  var destination: GatewaysViewModel.Destination? {
    if case .ready(let destination) = resolution { return destination }
    return nil
  }

  var canStart: Bool { gateways.canStartNewChat(resolution) }

  /// Sends the draft in a new chat. Returns what to open, or `nil` while a computer is being
  /// chosen (see `pending`) or the chosen one isn't live; the draft is kept either way.
  func send() -> Opened? {
    request(.send(HomeFirstMessage(text: draft, attachments: attachments)))
  }

  /// A new, empty chat: the computer to make it on, or `nil` while one is being chosen.
  func compose() -> Opened? {
    request(.compose)
  }

  /// Why starting is blocked, in plain words, when the chosen computer isn't live.
  var blockedReason: String? {
    guard case .unavailable(let gatewayID) = resolution else { return nil }
    let name = gateways.label(for: gatewayID) ?? "This computer"
    return "\(name) isn’t connected"
  }

  /// The sidebar's New chat: the computer to make a chat on when one is clear, else `nil`,
  /// meaning go to Home. With no clear computer it asks there (see `pending`); it never picks
  /// a computer itself.
  func sidebarNewChat() -> GatewaysViewModel.Destination? {
    guard case .ready = resolution else {
      _ = compose()
      return nil
    }
    return destination
  }

  /// Completes `request` on the chosen computer, which the chooser then keeps showing.
  func choose(_ gatewayID: GatewayID, for request: Request) -> Opened? {
    pending = nil
    picked = gatewayID
    guard case .ready(let destination) = gateways.resolveNewChat(on: gatewayID) else {
      return nil
    }
    return perform(request, at: destination)
  }

  /// Drops a request waiting for a computer. The draft was never taken, so it is still there.
  func cancel() {
    pending = nil
  }

  /// Makes an empty chat on `destination`, remembering the computer only once it is made.
  func create(at destination: GatewaysViewModel.Destination) async -> GatewayItemID? {
    guard let id = await destination.store.create() else { return nil }
    gateways.noteNewChatMade(on: destination)
    return GatewayItemID(gateway: destination.gateway, raw: id)
  }

  /// A first message whose chat couldn't be made comes back to the composer, unless something
  /// new is typed. With a chooser, one bounced by any computer here comes back, and the chooser
  /// moves to that computer so sending again goes where it was meant to.
  func restoreReturned() {
    guard draft.isEmpty, attachments.isEmpty else { return }
    let entries = outgoing.returnedEntries(channel: nil)
    guard !entries.isEmpty else { return }
    let entry: GatewayEntryKey?
    var computer: GatewayID?
    if gateways.showsComputerSwitcher {
      // Every message comes back with its own computer, so it can only go where it was meant
      // to; one whose computer isn't here stays returned.
      let owned = entries.compactMap { key -> (GatewayEntryKey, GatewayID)? in
        guard let key, let id = gateways.computerID(forEntry: key) else { return nil }
        return (key, id)
      }
      guard
        let match = owned.first(where: { $0.1 == selectedTarget }) ?? owned.first
      else { return }
      entry = match.0
      computer = match.1
    } else {
      let current = gateways.currentDestination.entry
      guard entries.contains(current) else { return }
      entry = current
    }
    guard let first = outgoing.takeReturned(channel: nil, entry: entry) else { return }
    draft = first.text
    attachments = first.attachments
    if let computer { picked = computer }
  }

  private func request(_ request: Request) -> Opened? {
    switch resolution {
    case .ready(let destination):
      return perform(request, at: destination)
    case .ask:
      pending = request
      return nil
    case .unavailable:
      return nil
    }
  }

  private func perform(_ request: Request, at destination: GatewaysViewModel.Destination)
    -> Opened
  {
    switch request {
    case .send(let first):
      draft = ""
      attachments = []
      let gateways = self.gateways
      let id = outgoing.start(
        first, channel: nil, entry: destination.entry, store: destination.store,
        onMade: { gateways.noteNewChatMade(on: destination) })
      return .chat(GatewayItemID(gateway: destination.gateway, raw: id))
    case .compose:
      return .compose(destination)
    }
  }
}
