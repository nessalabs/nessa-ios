import Foundation

/// Coordinates choosing a target computer and creating a new task across gateways using the
/// same `ComputerTargetChooser` rules as Home's composer: a clear, live computer opens the
/// sheet; otherwise the person picks one, told why when the chosen one can't take it. It never
/// falls back to another computer on its own.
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

  /// Whether the person may pick the computer: not inside one project, and 2+ computers.
  var canChooseComputer: Bool {
    fixedGateway == nil && gateways.showsComputerSwitcher
  }

  /// Computers that can take a new task now, in the chooser's order.
  var capableComputers: [Computer] {
    gateways.computers.filter { canCreate(on: $0.gatewayID) }
  }

  func canCreate(on gatewayID: GatewayID) -> Bool {
    gateways.destination(for: gatewayID).map(Self.canCreate(at:)) == true
  }

  /// Whether New task is offered: the resolved computer can take one, or the person can pick
  /// another computer that can. An offline or unable default never hides it while another
  /// computer could take the task.
  var canCreate: Bool {
    if case .ready(let destination) = resolution, Self.canCreate(at: destination) { return true }
    return canChooseComputer && !capableComputers.isEmpty
  }

  static func canCreate(at destination: GatewaysViewModel.Destination) -> Bool {
    destination.store.connected && destination.tasks.available
      && destination.tasks.abilities.contains(.create)
  }

  /// Why the chosen computer can't take a new task, in plain words; `nil` when it can or
  /// when none is chosen yet.
  var blockedReason: String? {
    switch resolution {
    case .unavailable(let gatewayID):
      let name = gateways.label(for: gatewayID) ?? "This computer"
      return "\(name) isn’t connected"
    case .ready(let destination) where !Self.canCreate(at: destination):
      let name = gateways.label(for: destination.gateway) ?? "This computer"
      return destination.store.connected ? "\(name) can’t add tasks" : "\(name) isn’t connected"
    case .ready, .ask:
      return nil
    }
  }

  /// Begins creating a task: opens the sheet when the resolved computer can take it, else
  /// asks the person to pick one (showing `blockedReason`). Never falls back on its own.
  @discardableResult
  func start() -> GatewaysViewModel.Destination? {
    if case .ready(let destination) = resolution, Self.canCreate(at: destination) {
      sheetDestination = destination
      return destination
    }
    if canChooseComputer && !capableComputers.isEmpty { asking = true }
    return nil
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

  /// Moves the open sheet to `gatewayID` when that computer can take the task; otherwise the
  /// sheet keeps its computer.
  func switchSheet(to gatewayID: GatewayID) {
    guard sheetDestination != nil, canChooseComputer,
      let destination = gateways.destination(for: gatewayID), Self.canCreate(at: destination)
    else { return }
    target.picked = gatewayID
    sheetDestination = destination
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
