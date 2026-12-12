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
