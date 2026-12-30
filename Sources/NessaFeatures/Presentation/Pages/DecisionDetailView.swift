import NessaDesignSystem
import SwiftUI

/// Design-doc reader for one decision: the question, the agent's recommendation,
/// the Markdown background, what the agent checked, and the exact request, with Decide at
/// the foot, which raises the answers at any point while reading.
struct DecisionDetailView: View {
  let permission: NessaPermission
  let source: DecisionSource
  let background: String?
  var queuePosition: (current: Int, total: Int)? = nil
  var onOpenThread: (() -> Void)? = nil
  /// Sends the answer. The page stays as it is until the gateway has taken it.
  let onAnswer: (NessaPermission.Option) async -> DecisionAnswer
  @State private var deciding = false
  @Environment(\.nessaMetrics) private var metrics
  /// The submitted choice, sent once the sheet has finished sliding away so the
  /// move to the next decision doesn't fight the dismissal.
  @State private var submitted: NessaPermission.Option?
  @State private var sending = false
  @State private var failure: String?

  var body: some View {
    let decision = NessaDecision.from(permission: permission, fallbackBackground: background)
    WorkScreen(title: source.chatName, actions: actions) {
      ScrollView {
        VStack(alignment: .leading, spacing: NessaSpacing.xl) {
          header(decision)
          GrantLines(decision.grants)
          if let choice = decision.recommendedChoice, let reason = decision.reason, !reason.isEmpty {
            recommendation(choice.label, reason: reason)
          }
          if let body = decision.background, !body.isEmpty {
            MessageMarkdown(body, editorial: true)
              .font(NessaDocumentStyle.body)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
          if !decision.steps.isEmpty {
            section("What \(source.agentName) checked") { steps(decision.steps) }
          }
          if let spec = decision.commandOrSpec, !spec.isEmpty {
            section(DecisionCategoryPill.label(for: decision.toolName)) {
              NessaCard {
                Text(spec)
                  .nessaFont(.mono)
                  .lineSpacing(MessagesStyle.permissionRequestLineSpacing)
                  .textSelection(.enabled)
              }
            }
          }
        }
        .padding(.horizontal, MessagesStyle.horizontal)
        .padding(.top, NessaSpacing.sm)
        .padding(.bottom, NessaSpacing.xl)
      }
      .messagesScrollEdges()
      .messagesAmbientGround()
    } foot: {
      decideButton
    }
    .sheet(isPresented: $deciding, onDismiss: sendSubmitted) {
      DecisionOptionsSheet(decision: decision) { answers in
        // The wire answers a decision with one option (its one `OwnerAsk` question), so the
        // form built from it returns exactly one.
        submitted = answers.first
        deciding = false
      }
    }
    .answerFailureAlert($failure)
    .foregroundStyle(MessagesStyle.foreground)
  }

  private var actions: [NessaAction] {
    onOpenThread.map { [NessaAction("Open chat", icon: .chats, run: $0)] } ?? []
  }

  private func sendSubmitted() {
    guard let option = submitted else { return }
    submitted = nil
    sending = true
    Task {
      let answer = await onAnswer(option)
      sending = false
      if case .failed(let words) = answer { failure = words }
    }
  }

  private func header(_ decision: NessaDecision) -> some View {
    VStack(alignment: .leading, spacing: NessaSpacing.md) {
      HStack(spacing: NessaSpacing.xs) {
        NessaAgentAvatar(agent: source.agentName, size: metrics.stackedAvatarSize)
        Text([source.projectName, source.agentName].filter { !$0.isEmpty }.joined(separator: ", "))
          .frame(maxWidth: .infinity, alignment: .leading)
        if let place = placeInQueue { Text(place).monospacedDigit() }
      }
      .nessaFont(.age)
      .foregroundStyle(NessaColor.quietInk)
      .accessibilityElement(children: .combine)
      VStack(alignment: .leading, spacing: NessaSpacing.xs) {
        Text(decision.question)
          .nessaFont(.pageTitle)
          .foregroundStyle(NessaColor.ink)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityAddTraits(.isHeader)
        if let summary = decision.summary, !summary.isEmpty {
          Text(summary)
            .nessaFont(.text)
            .foregroundStyle(NessaColor.quietInk)
            .lineSpacing(NessaDocumentStyle.lineSpacing)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
    }
  }

  private var placeInQueue: String? {
    guard let queuePosition, queuePosition.total > 1 else { return nil }
    return "\(queuePosition.current) of \(queuePosition.total)"
  }

  /// The agent's pick and why (`OwnerAsk.recommended` + `reason`).
  private func recommendation(_ label: String, reason: String) -> some View {
    section("Recommended") {
      NessaCard {
        VStack(alignment: .leading, spacing: NessaSpacing.xs) {
          Text(label)
            .nessaFont(.textSemibold)
            .foregroundStyle(NessaColor.ink)
          Text(reason)
            .nessaFont(.secondLine)
            .foregroundStyle(NessaColor.quietInk)
            .lineSpacing(NessaSpacing.xxs)
        }
        .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  private func steps(_ steps: [String]) -> some View {
    NessaCard {
      VStack(alignment: .leading, spacing: NessaSpacing.sm) {
        ForEach(Array(steps.enumerated()), id: \.offset) { _, step in
          Label {
            Text(step)
              .nessaFont(.secondLine)
              .foregroundStyle(NessaDocumentStyle.bodyInk)
              .lineSpacing(NessaSpacing.xxs)
          } icon: {
            NessaIcon(.check, size: NessaSpacing.md)
              .foregroundStyle(NessaColor.quietInk)
          }
        }
      }
    }
  }

  private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: NessaSpacing.xs) {
      NessaGroupTitle(title)
      content()
    }
  }

  private var decideButton: some View {
    Button { deciding = true } label: {
      Text(sending ? "Sending…" : "Decide").frame(maxWidth: .infinity)
    }
    .buttonStyle(.nessaPrimary)
    .disabled(sending)
    .workFoot()
    .accessibilityLabel(sending ? "Sending your answer" : "Open decision options")
  }
}
