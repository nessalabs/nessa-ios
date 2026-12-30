import Foundation
import SwiftUI

/// Coordinator that reads ``GatewaysViewModel`` and projects plain ``TodayValues``
/// into ``TodayScreen``.
struct TodayCoordinator: View {
  let gateways: GatewaysViewModel
  var selectedChatID: GatewayItemID? = nil
  let onOpenChat: (GatewayItemID) -> Void
  let onOpenQuestion: (GatewayItemID) -> Void
  let onOpenSearch: () -> Void
  var onOpenSettings: (() -> Void)? = nil

  var body: some View {
    let nowMs = Date().timeIntervalSince1970 * 1000
    let values = buildValues(nowMs: nowMs)
    let actions = TodayActions(
      openChat: { id in onOpenChat(id) },
      openQuestion: { id in onOpenQuestion(id) },
      answerQuestion: { id, optionID in
        Task {
          await answer(chatID: id, optionID: optionID)
        }
      },
      openSearch: { onOpenSearch() },
      openSettings: onOpenSettings,
      refresh: { await gateways.refreshAll() }
    )

    TodayScreen(values: values, actions: actions)
  }

  private func buildValues(nowMs: Double) -> TodayValues {
    let questions = gateways.decisions.map { decision -> TodayQuestionValue in
      let store = gateways.store(for: decision.id.gateway)
      let agent = store?.knownAgent(for: decision.id.raw)
      let sourceParts = [decision.source.projectName, decision.computerLabel]
        .compactMap { $0 }
        .filter { !$0.isEmpty }
      let sourceLabel = sourceParts.isEmpty ? decision.source.agentName : sourceParts.joined(separator: " · ")

      let options: [TodayQuestionOptionValue] = (decision.permission?.options ?? []).map { option in
        TodayQuestionOptionValue(
          id: option.id,
          title: option.label,
          rationale: nil,
          isRecommended: false
        )
      }

      return TodayQuestionValue(
        id: decision.id,
        title: decision.permission?.title ?? decision.source.chatName,
        prompt: decision.source.preview ?? "",
        sourceLabel: sourceLabel,
        agent: agent,
        options: options
      )
    }

    let workingIDs = gateways.agentsGlance.ids(.working)
    let showLabels = gateways.showsComputerLabels
    let working: [TodayChatRowValue] = workingIDs.compactMap { itemID in
      guard let store = gateways.store(for: itemID.gateway),
        let conversation = store.visibleConversations.first(where: { $0.id == itemID.raw })
      else { return nil }

      let title = Self.displayTitle(for: conversation)
      let computer = showLabels ? gateways.label(for: itemID.gateway) : nil
      let detailParts = [computer, conversation.preview?.trimmingCharacters(in: .whitespacesAndNewlines)]
        .compactMap { $0 }
        .filter { !$0.isEmpty }
      let detail = detailParts.isEmpty ? "Working…" : detailParts.joined(separator: " · ")

      return TodayChatRowValue(
        id: itemID,
        title: title,
        detail: detail,
        age: TodayValues.formatAge(updatedAtMs: conversation.updatedAtMs, nowMs: nowMs),
        agent: store.knownAgent(for: itemID.raw),
        state: .working(done: nil, total: nil),
        isSelected: itemID == selectedChatID
      )
    }

    return TodayValues(questions: questions, working: working)
  }

  private func answer(chatID: GatewayItemID, optionID: String) async {
    guard let decision = gateways.decisions.first(where: { $0.id == chatID }),
      let permission = decision.permission,
      let option = permission.options.first(where: { $0.id == optionID })
    else { return }
    _ = await gateways.answer(permission, option: option, in: chatID)
  }

  private static func displayTitle(for conversation: NessaConversation) -> String {
    let trimmed = conversation.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return trimmed.isEmpty ? "Untitled chat" : trimmed
  }
}
