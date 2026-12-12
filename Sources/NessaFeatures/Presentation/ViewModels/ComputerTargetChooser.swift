import Foundation

/// Shared target-computer selection for creating a new item (chat or task) across gateways.
///
/// Follows `NewChatTarget.choose` and `GatewaysViewModel.resolveNewChat` semantics:
/// - With fewer than two computers, resolves `.ready` to the current destination.
/// - With two or more computers, uses an explicit `picked` override while present, else
///   `defaultNewChatGatewayID`. Returns `.ask` when no default is clear and `.unavailable`
///   when the chosen computer isn't live — never falling back to another Mac.
/// - `noteSucceeded(on:)` updates `lastUsedComputer` only after creation succeeds.
@Observable
@MainActor final class ComputerTargetChooser {
  @ObservationIgnored let gateways: GatewaysViewModel
  /// The computer explicitly picked by the user, overriding the default while it is present.
  var picked: GatewayID?

  init(gateways: GatewaysViewModel) {
    self.gateways = gateways
  }

  /// The computer shown as selected: `picked` while present, else the default; `nil` with
  /// fewer than two computers (no chooser) or when the person must pick.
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

  /// Where a new item would go now, when that is decided and live.
  var destination: GatewaysViewModel.Destination? {
    if case .ready(let destination) = resolution { return destination }
    return nil
  }

  /// Why starting is blocked, in plain words, when the chosen computer isn't live.
  var blockedReason: String? {
    guard case .unavailable(let gatewayID) = resolution else { return nil }
    let name = gateways.label(for: gatewayID) ?? "This computer"
    return "\(name) isn’t connected"
  }

  /// Resolves an explicit choice and remembers it as `picked`. Never falls back to another Mac.
  func choose(_ gatewayID: GatewayID) -> GatewaysViewModel.Destination? {
    picked = gatewayID
    guard case .ready(let destination) = gateways.resolveNewChat(on: gatewayID) else {
      return nil
    }
    return destination
  }

  /// Remembers `destination` as the last computer used, only once creation has succeeded.
  func noteSucceeded(on destination: GatewaysViewModel.Destination) {
    gateways.noteNewChatMade(on: destination)
  }
}

/// Coordinates choosing a target computer and creating a new task across gateways using the
/// same `ComputerTargetChooser` rules as Home's composer.
@Observable
@MainActor final class NewTaskModel {
  let target: ComputerTargetChooser
  /// Fixed gateway when creating a task inside one project's Tasks screen.
  let fixedGateway: GatewayID?
  /// True while waiting for the person to pick a computer in the chooser dialog.
  private(set) var asking = false
  /// Resolved destination for presenting `NewTaskSheet`.
  var sheetDestination: GatewaysViewModel.Destination?

  init(gateways: GatewaysViewModel, fixedGateway: GatewayID? = nil) {
    self.target = ComputerTargetChooser(gateways: gateways)
    self.fixedGateway = fixedGateway
  }

  var gateways: GatewaysViewModel { target.gateways }

  var resolution: GatewaysViewModel.NewChatResolution {
    if let fixedGateway {
      guard let destination = gateways.destination(for: fixedGateway) else {
        return .unavailable(fixedGateway)
      }
      return .ready(destination)
    }
    return target.resolution
  }

  /// Whether a new task can be created now: on the resolved computer, or on at least one
  /// computer while asking. Never falls back when `.unavailable`.
  var canCreate: Bool {
    switch resolution {
    case .ready(let destination):
      return Self.canCreate(at: destination)
    case .ask:
      return gateways.computers.contains { computer in
        guard let destination = gateways.destination(for: computer.gatewayID) else {
          return false
        }
        return Self.canCreate(at: destination)
      }
    case .unavailable:
      return false
    }
  }

  static func canCreate(at destination: GatewaysViewModel.Destination) -> Bool {
    destination.tasks.available && destination.tasks.abilities.contains(.create)
  }

  /// Begins creating a task: opens the sheet if a computer is ready and capable, asks when
  /// unclear, and does nothing when the chosen computer is unavailable.
  @discardableResult
  func start() -> GatewaysViewModel.Destination? {
    switch resolution {
    case .ready(let destination):
      guard Self.canCreate(at: destination) else { return nil }
      sheetDestination = destination
      return destination
    case .ask:
      asking = true
      return nil
    case .unavailable:
      return nil
    }
  }

  /// Completes a pending ask with `gatewayID`. Returns the destination when ready and capable;
  /// never falls back to another computer.
  @discardableResult
  func choose(_ gatewayID: GatewayID) -> GatewaysViewModel.Destination? {
    asking = false
    guard let destination = target.choose(gatewayID), Self.canCreate(at: destination) else {
      return nil
    }
    sheetDestination = destination
    return destination
  }

  func cancelAsk() {
    asking = false
  }

  /// Creates `draft` on `destination` and updates `lastUsedComputer` only if creation succeeds.
  @discardableResult
  func create(_ draft: NessaTaskDraft, on destination: GatewaysViewModel.Destination) async
    -> NessaTask?
  {
    let created = await destination.tasks.create(draft)
    if created != nil {
      target.noteSucceeded(on: destination)
    }
    return created
  }
}
