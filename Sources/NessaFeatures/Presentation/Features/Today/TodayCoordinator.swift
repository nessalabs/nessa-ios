import Foundation
import SwiftUI

/// Coordinator that reads ``GatewaysViewModel`` and projects plain ``TodayValues``
/// into ``TodayScreen``.
struct TodayCoordinator: View {
  let gateways: GatewaysViewModel
  var selectedChatID: GatewayItemID? = nil
  var questionsBeside = false
  var shownQuestionID: GatewayItemID? = nil
  let onOpenChat: (GatewayItemID) -> Void
  let onOpenQuestion: (GatewayItemID) -> Void
  let onOpenSearch: () -> Void
  var onOpenSettings: (() -> Void)? = nil

  var body: some View {
    let nowMs = Date().timeIntervalSince1970 * 1000
    let values = buildValues(nowMs: nowMs)
    let actions = TodayActions(
      openChat: { id in onOpenChat(id) },
      openQuestion: { question in
        if question.review == nil { onOpenChat(question.id) } else { onOpenQuestion(question.id) }
      },
      answerQuestion: { question, optionID in await answer(question, optionID: optionID) },
      openSearch: { onOpenSearch() },
      openSettings: onOpenSettings,
      refresh: { await gateways.refreshAll() }
    )

    TodayScreen(
      values: values, actions: actions,
      computers: onOpenSettings != nil && gateways.showsComputerSwitcher
        ? ComputerDisplay.filterSection(of: gateways) : nil
    ) {
      UndeliveredChats(gateways: gateways, onOpen: onOpenChat)
    }
  }

  private func buildValues(nowMs: Double) -> TodayValues {
    let questions = gateways.decisions.map { decision in
      TodayQuestionValue(
        decision,
        agent: gateways.store(for: decision.id.gateway)?.knownAgent(for: decision.id.raw))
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

    return TodayValues(
      questions: questions, questionsBeside: questionsBeside, shownQuestionID: shownQuestionID,
      working: working,
      hasUndelivered: UndeliveredChats.any(in: gateways))
  }

  /// Answers the review the person read, never another that took its place in the chat.
  private func answer(_ question: TodayQuestionValue, optionID: String) async -> DecisionAnswer {
    guard
      let permission = gateways.decisions.first(where: { $0.id == question.id })?.permission,
      permission.review == question.review,
      let option = permission.options.first(where: { $0.id == optionID })
    else { return .failed("It isn’t waiting for an answer any more.") }
    return await gateways.answer(permission, option: option, in: question.id)
  }

  private static func displayTitle(for conversation: NessaConversation) -> String {
    let trimmed = conversation.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return trimmed.isEmpty ? "Untitled chat" : trimmed
  }
}
