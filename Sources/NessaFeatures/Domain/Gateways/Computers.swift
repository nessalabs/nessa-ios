import Foundation

/// What kind of computer/gateway an entry represents.
public enum ComputerKind: String, Hashable, Codable, Sendable, CaseIterable {
  case mac
  case organization
  case gateway
}

/// A known computer (gateway with a confirmed `GatewayID`) shown in filters and group headers.
public struct Computer: Equatable, Hashable, Codable, Sendable, Identifiable {
  public var id: GatewayID { gatewayID }
  public let gatewayID: GatewayID
  public let label: String
  public let kind: ComputerKind
  public let status: GatewayConnectionState

  public init(
    gatewayID: GatewayID,
    label: String,
    kind: ComputerKind,
    status: GatewayConnectionState
  ) {
    self.gatewayID = gatewayID
    self.label = label
    self.kind = kind
    self.status = status
  }
}

/// Which computer(s) a cross-Mac view is currently filtered to.
public enum ComputerFilter: Equatable, Hashable, Codable, Sendable {
  case all
  case one(GatewayID)

  public static let allToken = "all"

  /// Parses a persisted filter string (`"all"`, empty, or `nil` becomes `.all`).
  public static func parse(_ stored: String?) -> ComputerFilter {
    guard let stored, !stored.isEmpty, stored != allToken,
      let gatewayID = GatewayID(rawValue: stored)
    else { return .all }
    return .one(gatewayID)
  }

  /// Serializes this filter for persistence. Stand-in IDs are never persisted and fall back to `"all"`.
  public var serialized: String {
    switch self {
    case .all:
      return Self.allToken
    case .one(let gatewayID):
      return gatewayID.isStandIn ? Self.allToken : gatewayID.rawValue
    }
  }

  /// Effective filter shown in UI: falls back to `.all` when there are fewer than
  /// two computers, the ID is a stand-in, or the chosen computer is no longer present.
  public func shown(for computers: [Computer]) -> ComputerFilter {
    guard case .one(let gatewayID) = self, !gatewayID.isStandIn, computers.count >= 2 else {
      return .all
    }
    return computers.contains(where: { $0.gatewayID == gatewayID }) ? self : .all
  }

  /// Whether items from `gatewayID` pass this filter.
  public func shows(_ gatewayID: GatewayID) -> Bool {
    switch self {
    case .all:
      return true
    case .one(let chosen):
      return chosen == gatewayID
    }
  }
}

/// One group of projects/channels in the sidebar, optionally headed by its owning computer.
public struct ProjectGroup<Item> {
  public let computer: Computer?
  public let headed: Bool
  public let channels: [Item]

  public init(computer: Computer?, headed: Bool, channels: [Item]) {
    self.computer = computer
    self.headed = headed
    self.channels = channels
  }
}

extension ProjectGroup: Equatable where Item: Equatable {}
extension ProjectGroup: Hashable where Item: Hashable {}
extension ProjectGroup: Sendable where Item: Sendable {}

/// Port of desktop's `src/desktop/issues/model/computers.ts` helpers for iOS multi-gateway views.
///
/// Intentional parity differences from desktop `computers.ts`:
/// - `ComputerKind` models iOS entry sources (`.mac`, `.organization`, `.gateway`) rather than
///   desktop's `"local" | "ssh" | "cloud" | "remote"`, and does not pin a `"local"` host first.
/// - `computers(of:)` omits snapshots whose `gatewayID` is still `nil` (pre-handshake entries);
///   desktop snapshots always carry a `gatewayId`.
/// - `parse(_:)` validates `GatewayID` UTF-8 bounds and falls back to `.all` on invalid tokens.
/// - Equal-label tie-breaks in `computers(of:)` use byte-wise UTF-8 ordering on `gatewayID`
///   (matching `GatewayID` equality) rather than `localeCompare`.
/// - `projectGroups(_:computers:filter:)` operates on single-gateway `GatewayItem` values;
///   iOS does not have desktop's multi-place `places`/`homeGateway` project join model.
/// - `NewChatTarget` is an iOS-only helper for the Home composer Mac chooser.
public enum Computers {
  public static let allComputersToken = ComputerFilter.allToken

  /// Builds the sorted list of computers from gateway snapshots that have a known `GatewayID`.
  public static func computers(of snapshots: [GatewaySnapshot]) -> [Computer] {
    snapshots
      .compactMap { snapshot -> Computer? in
        guard let gatewayID = snapshot.gatewayID else { return nil }
        return Computer(
          gatewayID: gatewayID,
          label: snapshot.label,
          kind: snapshot.kind,
          status: snapshot.status
        )
      }
      .sorted { lhs, rhs in
        let labelOrder = lhs.label.localizedCompare(rhs.label)
        if labelOrder != .orderedSame {
          return labelOrder == .orderedAscending
        }
        return lhs.gatewayID.rawValue.utf8.lexicographicallyPrecedes(rhs.gatewayID.rawValue.utf8)
      }
  }

  public static func parse(_ stored: String?) -> ComputerFilter {
    ComputerFilter.parse(stored)
  }

  public static func serialize(_ filter: ComputerFilter) -> String {
    filter.serialized
  }

  public static func shownFilter(
    _ chosen: ComputerFilter,
    computers: [Computer]
  ) -> ComputerFilter {
    chosen.shown(for: computers)
  }

  public static func shows(_ filter: ComputerFilter, gatewayID: GatewayID) -> Bool {
    filter.shows(gatewayID)
  }

  /// Groups gateway-qualified channels by computer when showing `.all` across 2+ computers;
  /// otherwise returns a single unheaded group for the filtered channels.
  public static func projectGroups<Value>(
    _ channels: [GatewayItem<Value>],
    computers: [Computer],
    filter: ComputerFilter
  ) -> [ProjectGroup<GatewayItem<Value>>] {
    let shown = channels.filter { filter.shows($0.gateway) }
    if computers.count < 2 || filter != .all {
      let matchedComputer: Computer?
      switch filter {
      case .all:
        matchedComputer = nil
      case .one(let gatewayID):
        matchedComputer = computers.first(where: { $0.gatewayID == gatewayID })
      }
      return [ProjectGroup(computer: matchedComputer, headed: false, channels: shown)]
    }

    let known = Set(computers.map(\.gatewayID))
    var groups = computers.map { computer in
      ProjectGroup(
        computer: computer,
        headed: true,
        channels: shown.filter { $0.gateway == computer.gatewayID }
      )
    }
    let rest = shown.filter { !known.contains($0.gateway) }
    if !rest.isEmpty {
      groups.append(ProjectGroup(computer: nil, headed: false, channels: rest))
    }
    return groups
  }
}

/// Chooses the default target gateway for starting a new chat from Home.
public enum NewChatTarget {
  /// Returns the default target gateway in priority order:
  /// 1. The filter's Mac (if present in `computers`);
  /// 2. Else `lastUsed` if it is currently `.connected`;
  /// 3. Else the only `.connected` computer;
  /// 4. Else `nil` (meaning ask the user).
  public static func choose(
    filter: ComputerFilter,
    lastUsed: GatewayID?,
    computers: [Computer]
  ) -> GatewayID? {
    if case .one(let filteredID) = filter,
      computers.contains(where: { $0.gatewayID == filteredID })
    {
      return filteredID
    }
    if let lastUsed,
      computers.contains(where: { $0.gatewayID == lastUsed && $0.status == .connected })
    {
      return lastUsed
    }
    let connected = computers.filter { $0.status == .connected }
    if connected.count == 1 {
      return connected[0].gatewayID
    }
    return nil
  }
}
