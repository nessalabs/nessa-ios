import Foundation
import SwiftUI

/// Coordinator that reads ``GatewaysViewModel`` and projects ``ProjectsValues``
/// into ``ProjectsScreen``.
struct ProjectsCoordinator: View {
  let gateways: GatewaysViewModel
  var selectedProjectID: GatewayItemID? = nil
  var selectedChatID: GatewayItemID? = nil
  let onOpenProject: (GatewayItem<NessaChannel>) -> Void
  let onOpenProjectChats: (GatewayItem<NessaChannel>) -> Void
  let onOpenChat: (GatewayItemID) -> Void
  let onOpenSearch: () -> Void

  var body: some View {
    let nowMs = Date().timeIntervalSince1970 * 1000
    let channelGroups = gateways.projects
    let channelsByID = Dictionary(
      channelGroups.flatMap(\.channels).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    let values = buildValues(channelGroups: channelGroups, nowMs: nowMs)
    let actions = ProjectsActions(
      openProject: { id in
        if let item = channelsByID[id] {
          onOpenProject(item)
        }
      },
      openProjectChats: { id in
        if let item = channelsByID[id] {
          onOpenProjectChats(item)
        }
      },
      openChat: { id in onOpenChat(id) },
      openSearch: { onOpenSearch() },
      togglePin: { id in gateways.store(for: id.gateway)?.toggleProjectPin(id.raw) },
      refresh: { await gateways.refreshAll() }
    )

    ProjectsScreen(values: values, actions: actions)
  }

  private func buildValues(
    channelGroups: [ProjectGroup<GatewayItem<NessaChannel>>],
    nowMs: Double
  ) -> ProjectsValues {
    let activityByProject = gateways.projectActivity(on: channelGroups)
    let workingSet = Set(gateways.agentsGlance.ids(.working))
    let needsYouSet = Set(gateways.agentsGlance.ids(.needsYou))
    let (archived, unread) = (gateways.archivedChats, gateways.unreadChats)
    let chatsByProject = Dictionary(
      grouping: gateways.recents.filter { !archived.contains($0.id) },
      by: {
        GatewayItemID(gateway: $0.gateway, raw: $0.value.channelId ?? NessaChannel.defaultID)
      })
    func chatState(_ chat: GatewayItem<NessaConversation>) -> TodayChatState {
      .of(
        asks: needsYouSet.contains(chat.id),
        working: workingSet.contains(chat.id) || chat.value.running,
        unread: unread.contains(chat.id))
    }

    let groups: [ProjectsGroupValue] = channelGroups.enumerated().map { index, group in
      let rows: [ProjectRowValue] = group.channels.map { item in
        let store = gateways.store(for: item.gateway)
        let projectChats = chatsByProject[item.id] ?? []
        let workingAgents: [TodayChatRowValue] = projectChats.compactMap { chat in
          let state = chatState(chat)
          guard state != .done, state != .quiet else { return nil }
          let title = Self.displayTitle(for: chat.value)
          let detail = chat.value.preview?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Working…"
          return TodayChatRowValue(
            id: chat.id,
            title: title,
            detail: detail.isEmpty ? "Working…" : detail,
            age: TodayValues.formatAge(updatedAtMs: chat.value.updatedAtMs, nowMs: nowMs),
            agent: store?.knownAgent(for: chat.value.id),
            state: state,
            isSelected: chat.id == selectedChatID
          )
        }

        let activity = activityByProject[item.id]
        let age = activity?.latestMs.map { TodayValues.formatAge(updatedAtMs: $0, nowMs: nowMs) }
        let replies = projectChats.filter { unread.contains($0.id) }.count
        let detail: String
        if !workingAgents.isEmpty {
          detail = ProjectRowValue.summary(of: workingAgents)
        } else if activity?.waiting == true {
          detail = "Needs you"
        } else if replies > 0 {
          detail = replies == 1 ? "1 new reply" : "\(replies) new replies"
        } else {
          detail = item.value.folder.isEmpty ? "Project" : item.value.folder
        }

        return ProjectRowValue(
          id: item.id,
          name: item.value.name,
          detail: detail,
          age: age,
          workingAgents: workingAgents,
          isSelected: item.id == selectedProjectID,
          isPinned: store?.isProjectPinned(item.value.channelId) == true
        )
      }

      let groupID = group.computer?.gatewayID.rawValue ?? "group-\(index)"
      let title = group.headed ? group.computer?.label : nil
      return ProjectsGroupValue(id: groupID, title: title, projects: rows)
    }

    let unassignedChats: [TodayChatRowValue] = gateways.recents.compactMap { item in
      guard (item.value.channelId ?? NessaChannel.defaultID) == NessaChannel.defaultID,
        !archived.contains(item.id)
      else { return nil }
      let store = gateways.store(for: item.gateway)
      let preview = item.value.preview?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      return TodayChatRowValue(
        id: item.id,
        title: Self.displayTitle(for: item.value),
        detail: preview.isEmpty ? "Chat" : preview,
        age: TodayValues.formatAge(updatedAtMs: item.value.updatedAtMs, nowMs: nowMs),
        agent: store?.knownAgent(for: item.value.id),
        state: chatState(item),
        isSelected: item.id == selectedChatID
      )
    }

    return ProjectsValues(groups: groups, unassignedChats: unassignedChats)
  }

  private static func displayTitle(for conversation: NessaConversation) -> String {
    let trimmed = conversation.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return trimmed.isEmpty ? "Untitled chat" : trimmed
  }
}
