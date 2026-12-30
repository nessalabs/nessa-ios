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
      uniqueKeysWithValues: channelGroups.flatMap(\.channels).map { ($0.id, $0) }
    )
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

    let groups: [ProjectsGroupValue] = channelGroups.enumerated().map { index, group in
      let rows: [ProjectRowValue] = group.channels.map { item in
        let store = gateways.store(for: item.gateway)
        let projectChats = store?.conversations(inChannel: item.value.channelId) ?? []
        let workingAgents: [TodayChatRowValue] = projectChats.compactMap { chat in
          let chatID = GatewayItemID(gateway: item.gateway, raw: chat.id)
          let asks = needsYouSet.contains(chatID)
          guard asks || workingSet.contains(chatID) || chat.running else { return nil }
          let state: TodayChatState = asks
            ? .asks
            : .working(done: nil, total: nil)
          let title = Self.displayTitle(for: chat)
          let detail = chat.preview?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Working…"
          return TodayChatRowValue(
            id: chatID,
            title: title,
            detail: detail.isEmpty ? "Working…" : detail,
            age: TodayValues.formatAge(updatedAtMs: chat.updatedAtMs, nowMs: nowMs),
            agent: store?.knownAgent(for: chat.id),
            state: state,
            isSelected: chatID == selectedChatID
          )
        }

        let activity = activityByProject[item.id]
        let age = activity?.latestMs.map { TodayValues.formatAge(updatedAtMs: $0, nowMs: nowMs) }
        let detail: String
        if !workingAgents.isEmpty {
          detail = ProjectRowValue.summary(of: workingAgents)
        } else if activity?.waiting == true {
          detail = "Needs you"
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
      let store = gateways.store(for: item.gateway)
      guard (item.value.channelId ?? NessaChannel.defaultID) == NessaChannel.defaultID,
        store?.archivedChats.contains(item.value.id) != true
      else { return nil }
      let state: TodayChatState
      if needsYouSet.contains(item.id) {
        state = .asks
      } else if workingSet.contains(item.id) || item.value.running {
        state = .working(done: nil, total: nil)
      } else {
        state = .quiet
      }
      let preview = item.value.preview?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      return TodayChatRowValue(
        id: item.id,
        title: Self.displayTitle(for: item.value),
        detail: preview.isEmpty ? "Chat" : preview,
        age: TodayValues.formatAge(updatedAtMs: item.value.updatedAtMs, nowMs: nowMs),
        agent: store?.knownAgent(for: item.value.id),
        state: state,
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
