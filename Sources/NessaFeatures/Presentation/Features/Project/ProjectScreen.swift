import NessaDesignSystem
import SwiftUI

/// A project's chats: its coordinator first, then what waits for the person, what works and
/// what is finished. The chats that are in no project are listed the same way.
struct ProjectScreen: View {
  @Environment(\.nessaMetrics) private var metrics

  let values: ProjectValues
  let actions: ProjectActions

  var body: some View {
    NessaScreenFrame(values.name, detail: values.detail) {
      NessaIconButton(
        .plus, variant: .filled, accessibilityLabel: "New chat", action: actions.newChat)
    } content: {
      if values.groups.isEmpty {
        NessaEmptyPlace(
          icon: .chat, title: "No chats yet",
          actionTitle: "New chat", action: actions.newChat)
      } else {
        ScrollView {
          VStack(alignment: .leading, spacing: metrics.groupGap) {
            if let coordinator = values.groups.coordinator {
              row(coordinator, open: actions.openCoordinator)
            }
            group("Needs you", values.groups.needsYou)
            group("Working", values.groups.working)
            group("Earlier", values.groups.earlier)
          }
          .padding(.horizontal, metrics.pageMargin)
          .padding(.top, NessaSpacing.xs)
          .padding(.bottom, NessaSpacing.xl)
        }
        .refreshable { await actions.refresh() }
      }
    }
  }

  @ViewBuilder private func group(_ title: String, _ chats: [TodayChatRowValue]) -> some View {
    if !chats.isEmpty {
      NessaFoldingGroup(
        title: title, items: chats, initialLimit: ProjectChatGroups.initialGroupLimit,
        isFoldable: true, showAllLabel: { "Show \($0 - ProjectChatGroups.initialGroupLimit) more" }
      ) { chat in
        row(chat) { actions.openChat(chat.id) }
      }
    }
  }

  private func row(_ chat: TodayChatRowValue, open: @escaping () -> Void) -> some View {
    Button(action: open) {
      NessaListRow(title: chat.title, detail: chat.detail, isSelected: chat.isSelected) {
        NessaAgentAvatar(
          agent: chat.agent, progress: chat.state.progressMode, badge: chat.state.badge)
      } trailing: {
        NessaCountLabel(chat.age)
      }
    }
    .buttonStyle(.nessaPress)
  }
}

// MARK: - Previews

#if DEBUG
  private struct ProjectScreenPreview: View {
    var body: some View {
      let gateway = GatewayID.standIn("preview")
      let chats: [TodayChatRowValue] = (0..<20).map { index in
        TodayChatRowValue(
          id: GatewayItemID(gateway: gateway, raw: "work-\(index)"),
          title: "Feature slice \(index + 1)",
          detail: "Writing SwiftUI views",
          age: "\(index + 1)m",
          agent: index % 2 == 0 ? "claude" : "codex",
          state: index == 0 ? .asks : index < 9 ? .working(done: index % 4, total: 5) : .quiet)
      }
      ProjectScreen(
        values: ProjectValues(
          name: "Desktop app",
          groups: ProjectChatGroups.build(
            coordinator: TodayChatRowValue(
              id: GatewayItemID(gateway: gateway, raw: "coordinator"), title: "Coordinator",
              detail: "Four chats at work", age: "now", agent: "claude", state: .quiet,
              isSelected: true),
            chats: chats)),
        actions: ProjectActions())
    }
  }

  #Preview("Project — Duo (Dark)") {
    ProjectScreenPreview()
      .environment(\.nessaScreenPlacement, .list)
      .environment(\.nessaMetrics, .duo)
      .preferredColorScheme(.dark)
  }

  #Preview("Project — Phone (Light)") {
    ProjectScreenPreview()
      .preferredColorScheme(.light)
  }
#endif
