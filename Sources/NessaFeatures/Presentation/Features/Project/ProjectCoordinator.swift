import Foundation
import SwiftUI

/// Coordinator that reads ``GatewaysViewModel`` for one project and projects
/// ``ProjectValues`` into ``ProjectScreen``.
struct ProjectCoordinator: View {
  let gateways: GatewaysViewModel
  let project: GatewayItem<NessaChannel>
  var selectedChatID: GatewayItemID? = nil
  /// The coordinator's own chat is open beside the list.
  var coordinatorOpen = false
  let onOpenChat: (GatewayItemID) -> Void
  let onOpenCoordinator: (GatewayItem<NessaChannel>) -> Void
  let onNewChat: () -> Void

  var body: some View {
    TimelineView(.everyMinute) { time in
      ProjectScreen(
        values: values(nowMs: time.date.timeIntervalSince1970 * 1000),
        actions: ProjectActions(
          openChat: onOpenChat,
          openCoordinator: { onOpenCoordinator(project) },
          newChat: onNewChat,
          refresh: { await gateways.refreshAll() }))
    }
  }

  /// Chats in no project have no coordinator.
  private var isLoose: Bool { project.value.channelId == NessaChannel.defaultID }

  private func values(nowMs: Double) -> ProjectValues {
    let store = gateways.store(for: project.gateway)
    let working = Set(gateways.agentsGlance.ids(.working))
    let asking = Set(gateways.agentsGlance.ids(.needsYou))
    let unread = Set(store?.unreadChats ?? [])
    let chats =
      isLoose
      ? store?.looseConversations : store?.conversations(inChannel: project.value.channelId)

    let rows = (chats ?? []).map { chat -> TodayChatRowValue in
      let id = GatewayItemID(gateway: project.gateway, raw: chat.id)
      let state = TodayChatState.of(
        asks: asking.contains(id), working: working.contains(id) || chat.running,
        unread: unread.contains(chat.id))
      return TodayChatRowValue(
        id: id, title: Self.trimmed(chat.title) ?? "Untitled chat",
        detail: Self.trimmed(chat.preview) ?? "",
        age: TodayValues.formatAge(updatedAtMs: chat.updatedAtMs, nowMs: nowMs),
        agent: store?.knownAgent(for: chat.id) ?? project.value.agent, state: state,
        isSelected: id == selectedChatID)
    }
    return ProjectValues(
      name: isLoose ? "Not in a project" : project.value.name,
      groups: ProjectChatGroups.build(
        coordinator: isLoose ? nil : coordinator(among: rows), chats: rows))
  }

  /// The project's own chat, which stands first also before anything was said in it.
  private func coordinator(among rows: [TodayChatRowValue]) -> TodayChatRowValue {
    let made = project.value.coordinator.flatMap { id in rows.first { $0.id.raw == id } }
    return TodayChatRowValue(
      id: made?.id ?? GatewayItemID(gateway: project.gateway, raw: project.value.coordinator ?? ""),
      title: "Coordinator", detail: made?.detail ?? "", age: made?.age ?? "",
      agent: made?.agent ?? project.value.agent, state: made?.state ?? .quiet,
      isSelected: coordinatorOpen || made?.isSelected == true)
  }

  private static func trimmed(_ text: String?) -> String? {
    let text = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return text.isEmpty ? nil : text
  }
}
