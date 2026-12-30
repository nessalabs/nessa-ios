import Foundation
import SwiftUI

/// Coordinator that reads ``GatewaysViewModel`` and projects filtered ``SearchValues``
/// into ``SearchScreen``.
struct SearchCoordinator: View {
  let gateways: GatewaysViewModel
  let onOpenChat: (GatewayItemID) -> Void
  var onClose: (() -> Void)? = nil

  @State private var query = ""

  var body: some View {
    let nowMs = Date().timeIntervalSince1970 * 1000
    let allItems = buildItems(nowMs: nowMs)
    let filtered = SearchValues.filter(allItems, query: query)
    let values = SearchValues(query: query, results: filtered)
    let actions = SearchActions(
      openChat: { id in onOpenChat(id) },
      close: onClose.map { callback in { callback() } }
    )

    SearchScreen(query: $query, values: values, actions: actions)
  }

  private func buildItems(nowMs: Double) -> [SearchChatItem] {
    let workingSet = Set(gateways.agentsGlance.ids(.working))
    let needsYouSet = Set(gateways.agentsGlance.ids(.needsYou))
    let showLabels = gateways.showsComputerLabels

    var projectNames: [GatewayItemID: String] = [:]
    for group in gateways.projects {
      for channel in group.channels {
        projectNames[channel.id] = channel.value.name
      }
    }

    return gateways.recents.compactMap { item in
      let store = gateways.store(for: item.gateway)
      if store?.archivedChats.contains(item.value.id) == true { return nil }
      let state: TodayChatState
      if needsYouSet.contains(item.id) {
        state = .asks
      } else if workingSet.contains(item.id) || item.value.running {
        state = .working(done: nil, total: nil)
      } else {
        state = .quiet
      }

      let projectName = item.value.channelId.flatMap {
        projectNames[GatewayItemID(gateway: item.gateway, raw: $0)]
      }
      let title = item.value.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

      return SearchChatItem(
        id: item.id,
        title: title.isEmpty ? "Untitled chat" : title,
        preview: item.value.preview?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
        projectName: projectName,
        computerLabel: showLabels ? gateways.label(for: item.gateway) : nil,
        age: TodayValues.formatAge(updatedAtMs: item.value.updatedAtMs, nowMs: nowMs),
        agent: store?.knownAgent(for: item.value.id),
        state: state
      )
    }
  }
}
