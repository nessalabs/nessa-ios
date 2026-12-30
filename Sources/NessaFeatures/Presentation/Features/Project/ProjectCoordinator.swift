import Foundation
import SwiftUI

/// Coordinator that reads ``GatewaysViewModel`` for one project and projects
/// ``ProjectValues`` into ``ProjectScreen``.
struct ProjectCoordinator: View {
  let gateways: GatewaysViewModel
  let project: GatewayItem<NessaChannel>
  var hasRepository: Bool = true
  var selectedChatID: GatewayItemID? = nil
  let onOpenChat: (GatewayItemID) -> Void
  let onOpenCoordinator: (GatewayItem<NessaChannel>) -> Void
  let onOpenDetails: () -> Void
  let onToggleExpand: () -> Void
  var onBack: (() -> Void)? = nil

  @State private var selectedTab: ProjectPlaceTab = .coordinator

  var body: some View {
    let nowMs = Date().timeIntervalSince1970 * 1000
    let values = buildValues(nowMs: nowMs)
    let actions = ProjectActions(
      selectTab: { tab in selectedTab = tab },
      openChat: { id in onOpenChat(id) },
      openCoordinator: { onOpenCoordinator(project) },
      openDetails: { onOpenDetails() },
      toggleExpand: { onToggleExpand() },
      back: onBack.map { callback in { callback() } }
    )

    ProjectScreen(values: values, actions: actions)
  }

  private func buildValues(nowMs: Double) -> ProjectValues {
    let store = gateways.store(for: project.gateway)
    let workingSet = Set(gateways.agentsGlance.ids(.working))
    let needsYouSet = Set(gateways.agentsGlance.ids(.needsYou))
    let coordinatorRawID = project.value.coordinator

    let conversations = (store?.visibleConversations ?? []).filter {
      $0.channelId == project.value.id
    }

    var coordinatorRow: TodayChatRowValue?
    var otherChats: [TodayChatRowValue] = []

    for conversation in conversations {
      let itemID = GatewayItemID(gateway: project.gateway, raw: conversation.id)
      let state: TodayChatState
      if needsYouSet.contains(itemID) {
        state = .asks
      } else if workingSet.contains(itemID) || conversation.running {
        state = .working(done: nil, total: nil)
      } else {
        state = .quiet
      }

      let preview = conversation.preview?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      let row = TodayChatRowValue(
        id: itemID,
        title: Self.displayTitle(for: conversation, isCoordinator: conversation.id == coordinatorRawID),
        detail: preview.isEmpty ? "Chat" : preview,
        age: TodayValues.formatAge(updatedAtMs: conversation.updatedAtMs, nowMs: nowMs),
        agent: store?.knownAgent(for: conversation.id) ?? project.value.agent,
        state: state,
        isSelected: itemID == selectedChatID
      )

      if conversation.id == coordinatorRawID {
        coordinatorRow = row
      } else {
        otherChats.append(row)
      }
    }

    if coordinatorRow == nil, let coordinatorRawID {
      coordinatorRow = TodayChatRowValue(
        id: GatewayItemID(gateway: project.gateway, raw: coordinatorRawID),
        title: "Coordinator",
        detail: "Start coordinating \(project.value.name)",
        age: "now",
        agent: project.value.agent,
        state: .quiet,
        isSelected: false
      )
    }

    let groups = ProjectChatGroups.build(coordinator: coordinatorRow, chats: otherChats)
    return ProjectValues(
      id: project.id,
      name: project.value.name,
      folder: project.value.folder,
      hasRepository: hasRepository,
      selectedTab: selectedTab,
      chatGroups: groups,
      selectedChatID: selectedChatID
    )
  }

  private static func displayTitle(for conversation: NessaConversation, isCoordinator: Bool) -> String {
    let trimmed = conversation.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if !trimmed.isEmpty { return trimmed }
    return isCoordinator ? "Coordinator" : "Untitled chat"
  }
}
