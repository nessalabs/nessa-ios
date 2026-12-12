import Foundation

/// One status's gateway-qualified task rows under its header.
public struct GatewayTaskGroup: Hashable, Sendable, Identifiable {
  public var id: NessaTaskStatus { status }
  public let status: NessaTaskStatus
  public let tasks: [GatewayItem<NessaTask>]

  public init(status: NessaTaskStatus, tasks: [GatewayItem<NessaTask>]) {
    self.status = status
    self.tasks = tasks
  }
}

/// One computer's task groups when the Tasks list sections by computer (2+ computers,
/// filter `.all`), or a single unheaded section otherwise.
public struct GatewayTaskSection: Hashable, Sendable, Identifiable {
  public var id: String { computer?.gatewayID.rawValue ?? "all" }
  public let computer: Computer?
  public let headed: Bool
  public let groups: [GatewayTaskGroup]

  public init(computer: Computer?, headed: Bool, groups: [GatewayTaskGroup]) {
    self.computer = computer
    self.headed = headed
    self.groups = groups
  }
}

/// Per-gateway task boards merged across computers.
///
/// Colliding raw task IDs and `#n` numbers across different gateways remain distinct via
/// `GatewayItem<NessaTask>` / `GatewayItemID`.
public struct GatewayTaskBoards: Hashable, Sendable {
  public var boards: [GatewayID: NessaTaskBoard]

  public init(_ boards: [GatewayID: NessaTaskBoard] = [:]) {
    self.boards = boards
  }

  public var isEmpty: Bool {
    boards.values.allSatisfy(\.isEmpty)
  }

  public subscript(id: GatewayItemID) -> NessaTask? {
    boards[id.gateway]?[id.raw]
  }

  /// How many tasks each tab holds across matching gateways, before any search.
  public func counts(
    projectID: String? = nil,
    filter: ComputerFilter = .all
  ) -> [NessaTaskTab: Int] {
    var totals = Dictionary(uniqueKeysWithValues: NessaTaskTab.allCases.map { ($0, 0) })
    for (gatewayID, board) in boards where filter.shows(gatewayID) {
      let boardCounts = board.counts(in: projectID)
      for tab in NessaTaskTab.allCases {
        totals[tab, default: 0] += boardCounts[tab, default: 0]
      }
    }
    return totals
  }

  /// The tab's gateway-qualified rows grouped by status in the tab's order, newest first,
  /// filtered by every word of `query`, optional `projectID`, and `filter`.
  public func groups(
    tab: NessaTaskTab,
    query: String = "",
    projectID: String? = nil,
    filter: ComputerFilter = .all
  ) -> [GatewayTaskGroup] {
    var byStatus: [NessaTaskStatus: [GatewayItem<NessaTask>]] = [:]
    for (gatewayID, board) in boards where filter.shows(gatewayID) {
      for group in board.groups(tab: tab, query: query, projectID: projectID) {
        let items = group.tasks.map { GatewayItem(gateway: gatewayID, value: $0) }
        byStatus[group.status, default: []].append(contentsOf: items)
      }
    }
    return tab.statuses.compactMap { status in
      guard let held = byStatus[status], !held.isEmpty else { return nil }
      let sorted = held.sorted { lhs, rhs in
        if lhs.value.updatedAtMs != rhs.value.updatedAtMs {
          return lhs.value.updatedAtMs > rhs.value.updatedAtMs
        }
        if lhs.value.number != rhs.value.number {
          return lhs.value.number > rhs.value.number
        }
        return lhs.id.token < rhs.id.token
      }
      return GatewayTaskGroup(status: status, tasks: sorted)
    }
  }

  /// Sections tasks by computer when showing `.all` across 2+ computers; otherwise returns a
  /// single unheaded section for the filtered tasks.
  public func sections(
    tab: NessaTaskTab,
    query: String = "",
    projectID: String? = nil,
    priority: NessaTaskPriority? = nil,
    computers: [Computer],
    filter: ComputerFilter
  ) -> [GatewayTaskSection] {
    let applyPriority: ([GatewayTaskGroup]) -> [GatewayTaskGroup] = { groups in
      guard let priority else { return groups }
      return groups.compactMap { group in
        let held = group.tasks.filter { $0.value.priority == priority }
        return held.isEmpty ? nil : GatewayTaskGroup(status: group.status, tasks: held)
      }
    }

    if computers.count < 2 || filter != .all {
      let matchedComputer: Computer?
      switch filter {
      case .all:
        matchedComputer = nil
      case .one(let gatewayID):
        matchedComputer = computers.first(where: { $0.gatewayID == gatewayID })
      }
      let filtered = applyPriority(
        groups(tab: tab, query: query, projectID: projectID, filter: filter))
      return filtered.isEmpty
        ? []
        : [GatewayTaskSection(computer: matchedComputer, headed: false, groups: filtered)]
    }

    let known = Set(computers.map(\.gatewayID))
    var result: [GatewayTaskSection] = []
    for computer in computers {
      let filtered = applyPriority(
        groups(tab: tab, query: query, projectID: projectID, filter: .one(computer.gatewayID)))
      if !filtered.isEmpty {
        result.append(GatewayTaskSection(computer: computer, headed: true, groups: filtered))
      }
    }

    let unknownGateways = boards.keys
      .filter { !known.contains($0) }
      .sorted { $0.rawValue.utf8.lexicographicallyPrecedes($1.rawValue.utf8) }
    if !unknownGateways.isEmpty {
      var restBoards: [GatewayID: NessaTaskBoard] = [:]
      for gw in unknownGateways { restBoards[gw] = boards[gw] }
      let rest = applyPriority(
        GatewayTaskBoards(restBoards).groups(
          tab: tab, query: query, projectID: projectID, filter: .all))
      if !rest.isEmpty {
        result.append(GatewayTaskSection(computer: nil, headed: false, groups: rest))
      }
    }

    return result
  }
}
