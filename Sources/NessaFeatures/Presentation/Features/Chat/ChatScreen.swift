import NessaDesignSystem
import SwiftUI

/// Pure presentational chat screen: renders transcript messages, one-line tool call summaries,
/// compact plan steps, changed files review card, and a unified ``NessaMessageBox``.
public struct ChatScreen: View {
  private enum ActivePanel: Identifiable, Equatable {
    case toolCalls(ChatToolGroupValue)
    case plan
    case details

    var id: String {
      switch self {
      case .toolCalls(let group): "tools-\(group.id)"
      case .plan: "plan"
      case .details: "details"
      }
    }
  }

  @Environment(\.nessaMetrics) private var metrics
  @Environment(\.nessaScreenPlacement) private var placement
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  @State private var activePanel: ActivePanel?
  @State private var isPanelExpanded = false

  private let values: ChatScreenValues
  @Binding private var draft: String
  private let actions: ChatScreenActions

  /// Keeps long lines comfortably readable when expanded across a wide Duo detail column.
  private static let readableMaxWidth: CGFloat = 720

  public init(
    values: ChatScreenValues,
    draft: Binding<String>,
    actions: ChatScreenActions
  ) {
    self.values = values
    self._draft = draft
    self.actions = actions
  }

  public var body: some View {
    NessaScreenFrame(values.title, detail: values.subtitle, back: actions.onBack) {
      if values.pendingQuestionTitle != nil {
        NessaIconButton(.decisions, variant: .filled, accessibilityLabel: "Answer pending question") {
          actions.onOpenQuestion()
        }
      }
      NessaIconButton(.details, variant: .quiet, accessibilityLabel: "Chat details") {
        openPanel(.details)
      }
    } content: {
      ZStack(alignment: .bottom) {
        transcriptBody

        if placement == .detail, let panel = activePanel {
          floatingDetailPanel(panel)
            .padding(.horizontal, metrics.detailMargin)
            .padding(.bottom, NessaSpacing.sm)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
      }
    } foot: {
      NessaMessageBox(
        placeholder: "Message",
        text: $draft,
        mode: .multiLine,
        isSending: values.isWorking || values.isSending,
        onAttach: actions.onAttach,
        onVoice: actions.onVoice,
        onStop: actions.onStop,
        onSend: actions.onSend
      )
      .frame(maxWidth: placement == .detail ? Self.readableMaxWidth : .infinity)
      .frame(maxWidth: .infinity)
      .padding(.horizontal, horizontalMargin)
      .padding(.vertical, NessaSpacing.xs)
    }
    .sheet(item: phoneSheetBinding) { panel in
      panelContent(panel, allowExpandToggle: false)
    }
  }

  private var horizontalMargin: CGFloat {
    placement == .detail ? metrics.detailMargin : metrics.pageMargin
  }

  private var phoneSheetBinding: Binding<ActivePanel?> {
    Binding(
      get: { placement == .detail ? nil : activePanel },
      set: { newValue in
        if placement != .detail {
          activePanel = newValue
          if newValue == nil { isPanelExpanded = false }
        }
      }
    )
  }

  @ViewBuilder
  private var transcriptBody: some View {
    if values.entries.isEmpty && values.planSteps.isEmpty && values.changes == nil {
      NessaEmptyPlace(
        icon: .chat,
        title: "Start a conversation",
        subtitle: "Ask the agent to inspect files, run checks, or explain changes."
      )
    } else {
      ScrollView {
        LazyVStack(alignment: .leading, spacing: NessaSpacing.sm) {
          if let questionTitle = values.pendingQuestionTitle {
            pendingQuestionBanner(questionTitle)
          }

          ForEach(values.entries) { entry in
            switch entry {
            case .message(let message):
              messageRow(message)
            case .toolGroup(let group):
              ToolCallsSummaryRow(group: group) {
                openPanel(.toolCalls(group))
              }
            }
          }

          if !values.planSteps.isEmpty {
            planCard
          }

          if let changes = values.changes, changes.fileCount > 0 {
            changesCard(changes)
          }
        }
        .frame(maxWidth: placement == .detail ? Self.readableMaxWidth : .infinity, alignment: .leading)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, horizontalMargin)
        .padding(.vertical, NessaSpacing.md)
      }
    }
  }

  private func pendingQuestionBanner(_ title: String) -> some View {
    NessaCard {
      HStack(spacing: NessaSpacing.sm) {
        NessaAgentAvatar(agent: values.agentID, badge: .asks)

        VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
          Text("Waiting for your answer")
            .nessaFont(.age)
            .foregroundStyle(NessaColor.quietInk)
          Text(title)
            .nessaFont(.textSemibold)
            .foregroundStyle(NessaColor.ink)
            .lineLimit(2)
        }

        Spacer(minLength: NessaSpacing.xs)

        NessaMainButton("Answer", variant: .primary, isFullWidth: false) {
          actions.onOpenQuestion()
        }
      }
    }
  }

  @ViewBuilder
  private func messageRow(_ message: ChatMessageValue) -> some View {
    switch message.sender {
    case .person:
      HStack {
        Spacer(minLength: NessaSpacing.xl)
        VStack(alignment: .trailing, spacing: NessaSpacing.xxs) {
          Text(message.text)
            .nessaFont(.text)
            .foregroundStyle(NessaColor.onAccent)
            .textSelection(.enabled)
            .padding(.horizontal, NessaSpacing.md)
            .padding(.vertical, NessaSpacing.sm)
            .background(
              LinearGradient(
                colors: [NessaColor.accent, NessaColor.accentDeep],
                startPoint: .top,
                endPoint: .bottom
              ),
              in: RoundedRectangle(cornerRadius: NessaRadius.card, style: .continuous)
            )

          if let errorText = message.errorText {
            HStack(spacing: NessaSpacing.xs) {
              Text(errorText)
                .nessaFont(.age)
                .foregroundStyle(NessaColor.removed)
              if message.canRetry {
                NessaMainButton("Retry", variant: .quiet, isFullWidth: false) {
                  actions.onRetryMessage(message.id)
                }
              }
            }
          }
        }
      }

    case .agent(let name, let agentID):
      VStack(alignment: .leading, spacing: NessaSpacing.xs) {
        HStack(spacing: NessaSpacing.xs) {
          NessaAgentAvatar(agent: agentID, size: metrics.stackedAvatarSize)
          Text(name)
            .nessaFont(.age)
            .foregroundStyle(NessaColor.quietInk)
          if let timestamp = message.timestamp {
            NessaCountLabel(timestamp)
          }
        }

        NessaCard {
          VStack(alignment: .leading, spacing: NessaSpacing.xs) {
            Text(message.text)
              .nessaFont(.text)
              .foregroundStyle(NessaColor.ink)
              .textSelection(.enabled)

            if let errorText = message.errorText {
              Text(errorText)
                .nessaFont(.secondLine)
                .foregroundStyle(NessaColor.removed)
            }
          }
        }
      }
    }
  }

  private var planCard: some View {
    Button {
      openPanel(.plan)
    } label: {
      NessaCard {
        VStack(alignment: .leading, spacing: NessaSpacing.xs) {
          HStack {
            NessaGroupTitle("Plan", count: values.planSteps.count)
            NessaIcon(.chevronRight, size: 14)
              .foregroundStyle(NessaColor.quietInk)
          }
          NessaStepList(steps: values.planSteps, style: .compact)
        }
      }
    }
    .buttonStyle(.plain)
    .accessibilityHint("Opens full plan")
  }

  private func changesCard(_ changes: ChatChangesSummaryValue) -> some View {
    NessaCard {
      HStack(spacing: NessaSpacing.sm) {
        NessaIcon(.diff, size: 20)
          .foregroundStyle(NessaColor.quietInk)

        VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
          Text(changes.title)
            .nessaFont(.textSemibold)
            .foregroundStyle(NessaColor.ink)

          HStack(spacing: NessaSpacing.xs) {
            Text("+\(changes.additions)")
              .nessaFont(.count)
              .monospacedDigit()
              .foregroundStyle(NessaColor.added)
            Text("-\(changes.deletions)")
              .nessaFont(.count)
              .monospacedDigit()
              .foregroundStyle(NessaColor.removed)
          }
        }

        Spacer(minLength: NessaSpacing.xs)

        NessaMainButton("Review", variant: .quiet, isFullWidth: false) {
          actions.onOpenChanges()
        }
      }
    }
  }

  @ViewBuilder
  private func floatingDetailPanel(_ panel: ActivePanel) -> some View {
    panelContent(panel, allowExpandToggle: true)
      .frame(
        maxWidth: Self.readableMaxWidth,
        maxHeight: isPanelExpanded ? .infinity : 340
      )
  }

  @ViewBuilder
  private func panelContent(_ panel: ActivePanel, allowExpandToggle: Bool) -> some View {
    let toggleExpand: (() -> Void)? = allowExpandToggle ? {
      withAnimation(reduceMotion ? nil : NessaMotion.standard()) {
        isPanelExpanded.toggle()
      }
    } : nil

    switch panel {
    case .toolCalls(let group):
      ToolCallsPanel(
        group: group,
        isExpanded: isPanelExpanded,
        onToggleExpand: toggleExpand,
        onClose: closePanel
      )

    case .plan:
      NessaSheetFrame(
        title: "Plan",
        subtitle: "\(values.planSteps.count) steps",
        isExpanded: isPanelExpanded,
        onToggleExpand: toggleExpand,
        onClose: closePanel
      ) {
        ScrollView {
          NessaStepList(steps: values.planSteps, style: .full)
            .padding(NessaSpacing.md)
        }
      }

    case .details:
      ChatDetailsPanel(
        details: values.details,
        onOpenChanges: {
          closePanel()
          actions.onOpenChanges()
        },
        onSelectArtifact: { id in
          closePanel()
          actions.onSelectArtifact(id)
        },
        onClose: closePanel
      )
    }
  }

  private func openPanel(_ panel: ActivePanel) {
    withAnimation(reduceMotion ? nil : NessaMotion.standard()) {
      activePanel = panel
      isPanelExpanded = false
    }
  }

  private func closePanel() {
    withAnimation(reduceMotion ? nil : NessaMotion.standard()) {
      activePanel = nil
      isPanelExpanded = false
    }
  }
}

// MARK: - Previews

private struct ChatScreenPreview: View {
  @State private var draft = ""

  private let sampleValues = ChatScreenValues(
    title: "Rebuild design primitives",
    subtitle: "Claude · ios-v2-ui",
    agentID: "claude",
    entries: [
      .message(
        ChatMessageValue(
          id: "1",
          sender: .person,
          text: "Create the Step 6 screens using our new primitives and composites."
        )
      ),
      .toolGroup(
        ChatToolGroupValue(
          id: "tg-1",
          calls: [
            .init(id: "c1", kind: .read, title: "Read NessaScreenFrame.swift", detail: "315 lines", duration: "0.1s"),
            .init(id: "c2", kind: .read, title: "Read ChatDetailsSheet.swift", detail: "210 lines", duration: "0.1s"),
            .init(id: "c3", kind: .check, title: "Run verify_design_system.sh", detail: "Passed", duration: "0.4s"),
          ]
        )
      ),
      .message(
        ChatMessageValue(
          id: "2",
          sender: .agent(name: "Claude", agentID: "claude"),
          text: "I built the new Chat, Questions, Changes, and NewChat screens with strict screen/coordinator separation and zero raw styling.",
          timestamp: "1m"
        )
      ),
    ],
    planSteps: [
      .init(id: "s1", title: "Audit existing screens and view models", status: .done),
      .init(id: "s2", title: "Implement Chat, Questions, Changes, NewChat", status: .working),
      .init(id: "s3", title: "Run architecture and design-system checks", status: .coming),
    ],
    changes: ChatChangesSummaryValue(fileCount: 15, additions: 1420, deletions: 18),
    details: ChatDetailsValue(
      title: "Chat details",
      environmentProperties: [
        .init(id: "host", label: "Runs on", value: "MacBook Pro"),
        .init(id: "branch", label: "Branch", value: "ios-v2-ui"),
        .init(id: "changes", label: "Changes", value: "15 files", showsChevron: true),
      ],
      agentProperties: [
        .init(id: "agent", label: "Agent", value: "Claude"),
      ]
    ),
    isWorking: false
  )

  var body: some View {
    ChatScreen(values: sampleValues, draft: $draft, actions: ChatScreenActions(onBack: {}))
  }
}

#Preview("Chat — Dark") {
  ChatScreenPreview()
    .preferredColorScheme(.dark)
}

#Preview("Chat — Light") {
  ChatScreenPreview()
    .preferredColorScheme(.light)
}

#Preview("Chat — Duo Detail") {
  ChatScreenPreview()
    .environment(\.nessaScreenPlacement, .detail)
    .environment(\.nessaMetrics, .duo)
    .preferredColorScheme(.dark)
}
