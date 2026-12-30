import NessaDesignSystem
import SwiftUI

/// Today tab screen: waiting questions deck (omitted when empty) followed by
/// working chats across all projects and computers.
///
/// Pure drawing view: takes only ``TodayValues`` and ``TodayActions``.
struct TodayScreen<Undelivered: View>: View {
  @Environment(\.nessaMetrics) private var metrics
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  let values: TodayValues
  let actions: TodayActions
  /// Which computer's work every tab shows; nil with only one, or where the sidebar has it.
  var computers: NessaFilterSection? = nil
  @ViewBuilder let undelivered: Undelivered

  var body: some View {
    NessaScreenFrame("Today", isTabTitle: true) {
      NessaIconButton(
        .search,
        variant: .filled,
        accessibilityLabel: "Search chats",
        action: actions.openSearch
      )
      if let computers { NessaFilterMenu("Filter computers", sections: [computers]) }
      if let openSettings = actions.openSettings {
        NessaIconButton(
          .person, variant: .filled, accessibilityLabel: "Settings", action: openSettings)
      }
    } content: {
      if values.isEmpty {
        NessaEmptyPlace(
          icon: .agents,
          title: "All quiet",
          subtitle: "Questions and working chats across your projects will appear here.",
          refresh: actions.refresh
        )
      } else {
        ScrollViewReader { scroll in
          ScrollView {
            VStack(alignment: .leading, spacing: metrics.groupGap) {
              undelivered.padding(.horizontal, -metrics.pageMargin)
              if values.questionsBeside {
                NessaFoldingGroup(
                  title: "Needs you",
                  items: values.questions,
                  initialLimit: TodayValues.questionsInitialLimit,
                  isFoldable: false,
                  showAllLabel: { _ in "Show more" }
                ) { question in
                  QuestionRow(question: question, chosen: question.id == values.shownQuestionID) {
                    actions.openQuestion(question)
                  }
                }
              } else if values.showsQuestionsSection {
                QuestionDeck(
                  questions: values.questions,
                  onOpenQuestion: actions.openQuestion,
                  onAnswer: actions.answerQuestion,
                  onMoveOn: {
                    withAnimation(reduceMotion ? nil : NessaMotion.step) {
                      scroll.scrollTo(QuestionDeck.Place.top)
                    }
                  }
                )
              }

              if !values.working.isEmpty {
                NessaFoldingGroup(
                  title: "Working now",
                  items: values.working,
                  initialLimit: TodayValues.workingInitialLimit,
                  isFoldable: false,
                  showAllLabel: { _ in "Show more" }
                ) { row in
                  ChatRow(chat: row) { actions.openChat(row.id) }
                }
              }
            }
            .padding(.horizontal, metrics.pageMargin)
            .padding(.top, NessaSpacing.xs)
            .padding(.bottom, NessaSpacing.xl)
          }
          .nessaPullToRefresh {
            await actions.refresh()
          }
        }
      }
    }
  }
}

extension TodayScreen where Undelivered == EmptyView {
  init(values: TodayValues, actions: TodayActions) {
    self.init(values: values, actions: actions) { EmptyView() }
  }
}

// MARK: - Previews

#if DEBUG
private enum TodayPreviewFixtures {
  static let gateway = GatewayID.standIn("preview")

  static func workingRows(count: Int) -> [TodayChatRowValue] {
    let agents = ["claude", "codex", "gemini", nil]
    return (0..<count).map { index in
      let done = index % 2 == 0 ? (index % 4) + 1 : nil
      let total = done != nil ? 5 : nil
      return TodayChatRowValue(
        id: GatewayItemID(gateway: gateway, raw: "chat-\(index)"),
        title: "Agent task \(index + 1)",
        detail: index % 3 == 0 ? "Running unit tests across NessaFeatures" : "Editing SwiftUI layout",
        age: "\(index + 1)m",
        agent: agents[index % agents.count],
        state: .working(done: done, total: total)
      )
    }
  }

  static let sampleQuestions: [TodayQuestionValue] = [
    TodayQuestionValue(
      id: GatewayItemID(gateway: gateway, raw: "q-1"),
      title: "Merge token refactor?",
      prompt: "All verification scripts passed on ios-v2. Ready to push?",
      sourceLabel: "nessa-ios · Claude",
      agent: "claude",
      options: [
        TodayQuestionOptionValue(
          id: "yes",
          title: "Push to origin",
          rationale: "Keeps main untouched until Xcode checks run.",
          isRecommended: true
        ),
        TodayQuestionOptionValue(id: "wait", title: "Hold locally"),
      ]
    ),
    TodayQuestionValue(
      id: GatewayItemID(gateway: gateway, raw: "q-2"),
      title: "Allow git push?",
      prompt: "Agent wants to push branch ios-v2-ui.",
      sourceLabel: "nessa-ios · Codex",
      agent: "codex",
      options: [
        TodayQuestionOptionValue(id: "allow", title: "Allow once", isRecommended: true),
        TodayQuestionOptionValue(id: "deny", title: "Decline"),
      ]
    ),
  ]
}

#Preview("Today — 0 Agents (Dark)") {
  TodayScreen(values: TodayValues(), actions: TodayActions())
    .preferredColorScheme(.dark)
}

#Preview("Today — 1 Agent (Light)") {
  TodayScreen(
    values: TodayValues(
      questions: Array(TodayPreviewFixtures.sampleQuestions.prefix(1)),
      working: TodayPreviewFixtures.workingRows(count: 1)
    ),
    actions: TodayActions()
  )
  .preferredColorScheme(.light)
}

#Preview("Today — 20 Agents (Dark)") {
  TodayScreen(
    values: TodayValues(
      questions: TodayPreviewFixtures.sampleQuestions,
      working: TodayPreviewFixtures.workingRows(count: 20)
    ),
    actions: TodayActions()
  )
  .preferredColorScheme(.dark)
}

#Preview("Today — 20 Agents (Light)") {
  TodayScreen(
    values: TodayValues(
      questions: TodayPreviewFixtures.sampleQuestions,
      working: TodayPreviewFixtures.workingRows(count: 20)
    ),
    actions: TodayActions()
  )
  .preferredColorScheme(.light)
}
#endif
