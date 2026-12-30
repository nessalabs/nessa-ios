import NessaDesignSystem
import SwiftUI

/// Today tab screen: waiting questions deck (omitted when empty) followed by
/// working chats across all projects and computers.
///
/// Pure drawing view: takes only ``TodayValues`` and ``TodayActions``.
struct TodayScreen: View {
  @Environment(\.nessaMetrics) private var metrics

  let values: TodayValues
  let actions: TodayActions

  var body: some View {
    NessaScreenFrame("Today", isTabTitle: true) {
      NessaIconButton(
        .search,
        variant: .filled,
        accessibilityLabel: "Search chats",
        action: actions.openSearch
      )
      if let openSettings = actions.openSettings {
        NessaIconButton(
          .person, variant: .filled, accessibilityLabel: "Settings", action: openSettings)
      }
    } content: {
      if values.isEmpty {
        NessaEmptyPlace(
          icon: .agents,
          title: "All quiet",
          subtitle: "Questions and working chats across your projects will appear here."
        )
      } else {
        ScrollView {
          VStack(alignment: .leading, spacing: metrics.groupGap) {
            if values.showsQuestionsSection {
              QuestionDeck(
                questions: values.questions,
                onOpenQuestion: actions.openQuestion,
                onAnswer: actions.answerQuestion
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
                Button {
                  actions.openChat(row.id)
                } label: {
                  NessaListRow(
                    title: row.title,
                    detail: row.detail,
                    isSelected: row.isSelected
                  ) {
                    NessaAgentAvatar(
                      agent: row.agent,
                      progress: row.state.progressMode,
                      badge: row.state.badge
                    )
                  } trailing: {
                    NessaCountLabel(row.age)
                  }
                }
                .buttonStyle(.nessaPress)
              }
            }
          }
          .padding(.horizontal, metrics.pageMargin)
          .padding(.top, NessaSpacing.xs)
          .padding(.bottom, NessaSpacing.xl)
        }
        .refreshable {
          await actions.refresh()
        }
      }
    }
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
