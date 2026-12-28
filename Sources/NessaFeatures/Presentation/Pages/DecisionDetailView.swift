import NessaDesignSystem
import SwiftUI

/// Design-doc reader for one decision: the question, the agent's recommendation,
/// the Markdown background, what the agent checked, and the exact request, with a
/// floating Decide button that raises the options sheet at any point while reading.
struct DecisionDetailView: View {
  let permission: NessaPermission
  let source: DecisionSource
  let background: String?
  var queuePosition: (current: Int, total: Int)? = nil
  var onOpenThread: (() -> Void)? = nil
  /// Sends the answer. The page stays as it is until the gateway has taken it.
  let onAnswer: (NessaPermission.Option) async -> DecisionAnswer
  @State private var deciding = false
  @Environment(\.dynamicTypeSize) private var textSize
  @Environment(\.workColumn) private var column
  /// The submitted choice, sent once the sheet has finished sliding away so the
  /// move to the next decision doesn't fight the dismissal.
  @State private var submitted: NessaPermission.Option?
  @State private var sending = false
  @State private var failure: String?

  var body: some View {
    let decision = NessaDecision.from(permission: permission, fallbackBackground: background)
    ScrollView {
      VStack(alignment: .leading, spacing: NessaSpacing.lg) {
        header(decision)
        GrantLines(decision.grants)
        if let choice = decision.recommendedChoice, let reason = decision.reason, !reason.isEmpty {
          recommendation(choice.label, reason: reason)
        }
        Rectangle()
          .fill(NessaColor.hairline)
          .frame(height: MessagesStyle.rowDivider)
        if let body = decision.background, !body.isEmpty {
          MessageMarkdown(body, editorial: true)
            .font(NessaDocumentStyle.body)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        if !decision.steps.isEmpty {
          section("What \(source.agentName) checked") { steps(decision.steps) }
        }
        if let spec = decision.commandOrSpec, !spec.isEmpty {
          section(decision.toolName == "shell" ? "Command" : "Technical spec") {
            Text(spec)
              .font(NessaType.mono)
              .lineSpacing(MessagesStyle.permissionRequestLineSpacing)
              .textSelection(.enabled)
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(NessaSpacing.md)
              .nessaCard()
          }
        }
      }
      .padding(.horizontal, MessagesStyle.horizontal)
      .padding(.top, NessaSpacing.sm)
      .padding(.bottom, NessaDocumentStyle.floatingClearance)
    }
    .messagesScrollEdges()
    .messagesAmbientGround()
    .overlay(alignment: .bottomTrailing) { decideButton }
    .sheet(isPresented: $deciding, onDismiss: sendSubmitted) {
      DecisionOptionsSheet(decision: decision, projectName: source.projectName) { answers in
        // The wire answers a decision with one option (its one `OwnerAsk` question), so the
        // form built from it returns exactly one.
        submitted = answers.first
        deciding = false
      }
      // Half a screen would hide what is given, or the choices under it.
      .presentationDetents(
        decision.grants.isEmpty && !textSize.isAccessibilitySize ? [.medium, .large] : [.large])
      .presentationDragIndicator(.visible)
      .presentationBackground(MessagesStyle.background)
    }
    .answerFailureAlert($failure)
    .foregroundStyle(MessagesStyle.foreground)
    .navigationTitle(source.chatName)
    .nessaInlineNavigationTitle()
    .toolbar {
      // Beside a list the bar shares its row with the clock, and a title too wide for it is
      // dropped whole.
      BarTitle(
        source.chatName,
        maxWidth: column == .detail ? StepsStyle.titleWidthCrowded : StepsStyle.titleWidth)
      if let onOpenThread {
        ToolbarItem(placement: .automatic) {
          Button(action: onOpenThread) {
            NessaIcon(.chats, size: MessagesStyle.rowIcon)
              .foregroundStyle(MessagesStyle.foreground)
          }
          .buttonStyle(.nessaPress)
          .accessibilityLabel("Open chat")
        }
      }
    }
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
    VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      DecisionMetaLine(parts: metaParts, toolName: decision.toolName)
      Text(decision.question)
        .font(NessaDocumentStyle.title)
        .foregroundStyle(MessagesStyle.foreground)
        .lineSpacing(NessaSpacing.xxs)
        .fixedSize(horizontal: false, vertical: true)
      if let summary = decision.summary, !summary.isEmpty {
        Text(summary)
          .font(NessaDocumentStyle.body)
          .foregroundStyle(MessagesStyle.secondary)
          .lineSpacing(NessaDocumentStyle.lineSpacing)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  private var metaParts: [String] {
    var parts = [source.projectName, source.agentName]
    if let updatedAtMs = source.updatedAtMs { parts.append(RelativeAge.short(sinceMs: updatedAtMs)) }
    if let queuePosition, queuePosition.total > 1 {
      parts.append("\(queuePosition.current) of \(queuePosition.total)")
    }
    return parts
  }

  /// The agent's pick and why (`OwnerAsk.recommended` + `reason`).
  private func recommendation(_ label: String, reason: String) -> some View {
    VStack(alignment: .leading, spacing: NessaSpacing.xs) {
      (Text("Recommended  ·  ").foregroundStyle(NessaColor.accentInk)
        + Text(label).foregroundStyle(MessagesStyle.foreground))
        .font(MessagesStyle.caption.weight(.semibold))
      Text(reason)
        .font(NessaDocumentStyle.body)
        .foregroundStyle(NessaDocumentStyle.bodyInk)
        .lineSpacing(NessaDocumentStyle.lineSpacing)
        .fixedSize(horizontal: false, vertical: true)
    }
    .padding(NessaSpacing.md)
    .frame(maxWidth: .infinity, alignment: .leading)
    .nessaCard()
  }

  private func steps(_ steps: [String]) -> some View {
    VStack(alignment: .leading, spacing: NessaSpacing.xs) {
      ForEach(Array(steps.enumerated()), id: \.offset) { _, step in
        Label {
          Text(step)
            .font(NessaDocumentStyle.body)
            .foregroundStyle(NessaDocumentStyle.bodyInk)
            .lineSpacing(NessaDocumentStyle.lineSpacing)
        } icon: {
          Image(systemName: "checkmark")
            .font(MessagesStyle.smallIcon)
            .foregroundStyle(MessagesStyle.secondary)
        }
      }
    }
    .padding(NessaSpacing.md)
    .frame(maxWidth: .infinity, alignment: .leading)
    .nessaCard()
  }

  private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: NessaSpacing.xs) {
      Text(title)
        .font(NessaDocumentStyle.heading)
        .foregroundStyle(MessagesStyle.foreground)
        .accessibilityAddTraits(.isHeader)
      content()
    }
  }

  private var decideButton: some View {
    Button { deciding = true } label: {
      Label {
        Text(sending ? "Sending…" : "Decide").font(NessaDocumentStyle.body.weight(.semibold))
      } icon: {
        NessaIcon(.decisions, size: MessagesStyle.rowIcon)
      }
      .foregroundStyle(MessagesStyle.background)
      .padding(.horizontal, NessaSpacing.md)
      .frame(minHeight: NessaDocumentStyle.floatingButtonHeight)
      .background(MessagesStyle.foreground, in: Capsule())
      .shadow(
        color: NessaDocumentStyle.floatingShadow, radius: NessaDocumentStyle.floatingShadowRadius,
        y: NessaDocumentStyle.floatingShadowY)
    }
    .buttonStyle(.nessaPress)
    .disabled(sending)
    .padding(.trailing, MessagesStyle.horizontal)
    .padding(.bottom, NessaSpacing.md)
    .accessibilityLabel(sending ? "Sending your answer" : "Open decision options")
  }
}
