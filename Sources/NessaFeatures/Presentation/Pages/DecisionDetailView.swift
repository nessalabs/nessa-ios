import NessaDesignSystem
import SwiftUI

/// Design-doc reader for one decision: the question, the exact request, every answer in full, the
/// Markdown background and what the agent checked. The bar at the foot answers at any point while
/// reading: it goes with the recommended answer, or with the one picked by its letter or its card.
struct DecisionDetailView: View {
  /// How long an answer can be taken back before it is sent, as on the desktop.
  static let undoTime = Duration.seconds(4)

  let source: DecisionSource
  let queuePosition: (current: Int, total: Int)?
  let onOpenThread: (() -> Void)?
  /// Sends the answer. The page stays as it is until the gateway has taken it.
  let onAnswer: (NessaPermission.Option) async -> DecisionAnswer
  private let decision: NessaDecision
  @State private var form: DecisionFormModel
  /// The answer gone with, until its time to take it back is over.
  @State private var held: Held?
  @State private var sending = false
  @State private var failure: String?
  @Environment(\.nessaMetrics) private var metrics
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private struct Held: Equatable {
    let id = UUID()
    let option: NessaPermission.Option
    let title: String
  }

  init(
    permission: NessaPermission, source: DecisionSource, background: String?,
    queuePosition: (current: Int, total: Int)? = nil, onOpenThread: (() -> Void)? = nil,
    onAnswer: @escaping (NessaPermission.Option) async -> DecisionAnswer
  ) {
    self.source = source
    self.queuePosition = queuePosition
    self.onOpenThread = onOpenThread
    self.onAnswer = onAnswer
    let decision = NessaDecision.from(permission: permission, fallbackBackground: background)
    self.decision = decision
    _form = State(initialValue: DecisionFormModel(decision))
  }

  var body: some View {
    ScrollViewReader { scroll in
      WorkScreen(title: source.chatName, actions: actions) {
        page
      } foot: {
        if let question = form.current {
          NessaAnswerBar(
            answers: question.choices.map { .init(id: $0.id, title: $0.label) },
            picked: form.picked, suggested: form.suggested, phase: phase,
            onPick: { id in
              form.pick(id)
              withAnimation(reduceMotion ? nil : NessaMotion.standard()) { scroll.scrollTo(id) }
            },
            onGo: go, onUndo: { held = nil }
          )
          .padding(.vertical, NessaSpacing.xxs)
          .workFoot()
        }
      }
    }
    .sensoryFeedback(.selection, trigger: form.answers)
    .task(id: held) {
      guard held != nil, (try? await Task.sleep(for: Self.undoTime)) != nil else { return }
      sendHeld()
    }
    // Gone with is gone with: leaving the page or the app only ends the time to take it back.
    .onDisappear(perform: sendHeld)
    .onChange(of: scenePhase) { _, phase in if phase == .background { sendHeld() } }
    .answerFailureAlert($failure)
    .foregroundStyle(MessagesStyle.foreground)
  }

  private var page: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: NessaSpacing.xl) {
        header(decision)
        GrantLines(decision.grants)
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
        answers.disabled(held != nil || sending)
        if let body = decision.background, !body.isEmpty {
          MessageMarkdown(body, editorial: true)
            .font(NessaDocumentStyle.body)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        if !decision.steps.isEmpty {
          section("What \(source.agentName) checked") { steps(decision.steps) }
        }
      }
      .padding(.horizontal, MessagesStyle.horizontal)
      .padding(.top, NessaSpacing.sm)
      .padding(.bottom, NessaSpacing.xl)
    }
    // An answer scrolled to by its letter stops above the bar's fade.
    .safeAreaPadding(.bottom, MessagesStyle.headerFade)
    .messagesScrollEdges()
    .messagesAmbientGround()
  }

  /// Every answer with its letter, what it does and, on the recommended one, why. A decision with
  /// several questions shows them one tab at a time.
  @ViewBuilder private var answers: some View {
    if form.showsTabs {
      MessagesSegmentedControl(
        labels: form.tabLabels,
        selectedIndex: Binding(get: { form.tab }, set: { form.show(tab: $0) }),
        accessibilityLabel: "Questions",
        marked: form.answers.answered,
        oneLineLabels: true)
    }
    if let question = form.current {
      VStack(alignment: .leading, spacing: NessaSpacing.sm) {
        if form.showsTabs {
          Text(question.prompt)
            .nessaFont(.question)
            .foregroundStyle(NessaColor.ink)
            .fixedSize(horizontal: false, vertical: true)
        }
        NessaOptionList(
          options: question.choices.enumerated().map { index, choice in
            let isRecommended = question.recommendedIndex == index
            return NessaOptionList<String>.Option(
              id: choice.id, title: choice.label,
              rationale: Self.rationale(
                of: choice, reason: isRecommended ? decision.reason : nil),
              isRecommended: isRecommended, notes: Self.notes(on: choice))
          },
          on: .page,
          isLettered: true,
          selection: Binding(
            get: { form.picked }, set: { id in if let id { form.pick(id) } }))
      }
    }
  }

  /// What an answer does, then why the agent would take it.
  static func rationale(of choice: NessaDecision.Choice, reason: String?) -> String? {
    let lines = [choice.consequence, reason].compactMap(\.self).filter { !$0.isEmpty }
    return lines.isEmpty ? nil : lines.joined(separator: "\n")
  }

  /// How hard a choice is to take back and to do, then what speaks for and against it.
  static func notes(on choice: NessaDecision.Choice) -> [String] {
    let cost = [choice.undo?.label, choice.effort?.label].compactMap(\.self)
    return (cost.isEmpty ? [] : [cost.joined(separator: ", ")])
      + choice.pros.map { "+ \($0)" } + choice.cons.map { "− \($0)" }
  }

  private var actions: [NessaAction] {
    onOpenThread.map { [NessaAction("Open chat", icon: .chats, run: $0)] } ?? []
  }

  private var phase: NessaAnswerBar<String>.Phase {
    if sending { return .sending }
    return held.map { .held($0.title) } ?? .choosing
  }

  private func go() {
    // The wire answers a decision with one option (its one `OwnerAsk` question), so the form
    // built from it returns exactly one.
    guard held == nil, !sending, let option = form.go()?.first else { return }
    held = Held(
      option: option,
      title: decision.choices.first { $0.option.id == option.id }?.label ?? option.label)
  }

  private func sendHeld() {
    guard let option = held?.option else { return }
    held = nil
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
}
