import NessaDesignSystem
import SwiftUI

/// The chat something waits in, above its card where cards of several chats stand together. It
/// opens the chat.
struct AskSource: View {
  let chatName: String
  /// Nil in the default project.
  let channelName: String?
  /// Named where there is more than one Mac.
  var macName: String? = nil
  let onOpen: () -> Void

  var body: some View {
    Button(action: onOpen) {
      HStack(spacing: NessaSpacing.xs) {
        Text(chatName).lineLimit(1)
          .frame(maxWidth: .infinity, alignment: .leading)
        if let channelName { Text(channelName).lineLimit(1) }
        if let macName { MacSourceLabel(name: macName) }
        NessaIcon(.chevronRight, size: StepsStyle.lineChevron)
      }
      .font(StepsStyle.line)
      .foregroundStyle(WorkStyle.quietInk)
      .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
    .accessibilityHint("Opens the chat")
  }
}

/// Whatever a review asks, as the card that fits: a decision by its choices, or leave to run
/// something.
struct ReviewCard: View {
  let permission: NessaPermission
  var source: AskSource? = nil
  var changes: ChangeList? = nil
  var openChanges: () -> Void = {}
  var due: Date? = nil
  var onSay: ((String) -> Void)? = nil
  /// Opens what the agent wrote around a decision.
  var onRead: (() -> Void)? = nil
  let onAnswer: (NessaPermission.Option) async -> DecisionAnswer

  var body: some View {
    if NessaDecision.asks(permission) {
      DecisionCard(permission: permission, source: source, onRead: onRead, onAnswer: onAnswer)
    } else {
      PermissionCard(
        permission: permission, source: source, changes: changes, openChanges: openChanges,
        due: due, onSay: onSay, onAnswer: onAnswer)
    }
  }
}

/// Exactly what a request would do, wherever it is answered. Nothing the agent gave is left out.
struct RequestContents: View {
  let request: ApprovalRequest
  @Environment(\.dynamicTypeSize) private var textSize

  var isEmpty: Bool {
    request.subject == .none && request.fields.isEmpty && request.commits.isEmpty
  }

  var body: some View {
    if !isEmpty {
      VStack(alignment: .leading, spacing: StepsStyle.cardGap) {
        switch request.subject {
        case .command(let text): ExactText(text: text)
        case .change(let change): ExactChange(change: change)
        case .message(let text):
          Text(text).font(StepsStyle.step).foregroundStyle(WorkStyle.ink).textSelection(.enabled)
            .exactGround()
        case .none: EmptyView()
        }
        ForEach(request.fields) { field in
          VStack(alignment: .leading, spacing: MessagesStyle.rowLineGap) {
            Text(field.name).font(WorkStyle.rowDetail).foregroundStyle(WorkStyle.faintInk)
            ExactText(text: field.value)
          }
        }
        if !request.commits.isEmpty { commits }
      }
    }
  }

  private var commits: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(request.commits) { commit in
        HStack(alignment: .firstTextBaseline, spacing: StepsStyle.titleGap) {
          Text(commit.title).font(StepsStyle.line).foregroundStyle(WorkStyle.ink)
            .lineLimit(textSize.isAccessibilitySize ? 3 : 1)
            .frame(maxWidth: .infinity, alignment: .leading)
          Text(commit.short).font(StepsStyle.commitHash).foregroundStyle(WorkStyle.faintInk)
            .fixedSize()
        }
        .frame(minHeight: StepsStyle.commitHeight)
        .accessibilityElement(children: .combine)
      }
      if request.moreCommits > 0 {
        Text("And \(request.moreCommits) more").font(StepsStyle.line)
          .foregroundStyle(WorkStyle.quietInk)
          .frame(minHeight: StepsStyle.commitHeight)
      }
    }
  }
}

/// A waiting permission review, answered in place: a plain question, exactly what would happen,
/// and the answers. In a chat it stands alone; in the Agents view it also names the chat it
/// waits in, and that name opens the chat.
struct PermissionCard: View {
  let permission: NessaPermission
  var source: AskSource? = nil
  /// What the chat's work changed, shown with a push.
  var changes: ChangeList? = nil
  var openChanges: () -> Void = {}
  /// When it is answered by itself, on this phone's clock.
  var due: Date? = nil
  /// Sends the person's words to the agent once its request is refused; nil where there is no
  /// chat to say them in.
  var onSay: ((String) -> Void)? = nil
  let onAnswer: (NessaPermission.Option) async -> DecisionAnswer
  @State private var sending: NessaPermission.Option?
  @State private var failure: String?
  @State private var saying = false
  @State private var why = ""
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    let request = ApprovalRequest(permission)
    VStack(alignment: .leading, spacing: StepsStyle.cardGap) {
      if let source { source }
      AskTitle(title: request.title, detail: request.detail)
      RequestContents(request: request)
      if permission.push != nil, let changes {
        ChangedFilesRow(changes: changes, onCard: true, open: openChanges)
      }
      answers(request)
    }
    .askCard()
    .answerFailureAlert($failure)
  }

  private func answers(_ request: ApprovalRequest) -> some View {
    VStack(spacing: NessaSpacing.xs) {
      if saying, let deny = request.deny {
        AskField(prompt: "What should happen instead?", text: $why, startsFocused: true)
        Button(sending == nil ? "Deny and send" : "Sending…") { answer(deny, saying: why) }
          .buttonStyle(WorkButtonStyle(primary: true))
          .disabled(why.allSatisfy(\.isWhitespace))
        AskQuietButton(title: "Back") { turn(saying: false) }
      } else {
        WorkButtonRow {
          if let deny = request.deny { button(deny, "Deny", primary: false) }
          if let allow = request.allow { button(allow, "Allow once", primary: true) }
        }
        ForEach(request.others) { option in
          AskQuietButton(title: sending == option ? "Sending…" : option.label) { answer(option) }
        }
        if onSay != nil, request.deny != nil {
          AskQuietButton(title: "Deny and say why") { turn(saying: true) }
        }
        if let due, let deadline = permission.deadline {
          Text(
            "\(deadline.effect == "allow" ? "Allowed" : "Denied") by itself in \(Text(due, style: .relative))"
          )
          .font(WorkStyle.rowDetail).foregroundStyle(WorkStyle.faintInk)
          .multilineTextAlignment(.center)
        }
      }
    }
    .disabled(sending != nil)
  }

  /// Short words for the answer the agent itself says holds once; otherwise the agent's own.
  private func button(_ option: NessaPermission.Option, _ short: String, primary: Bool)
    -> some View
  {
    let words = option.remembers == false ? short : option.label
    return Button(sending == option ? "Sending…" : words) { answer(option) }
      .buttonStyle(WorkButtonStyle(primary: primary))
  }

  private func turn(saying: Bool) {
    withAnimation(reduceMotion ? nil : NessaMotion.morph) { self.saying = saying }
  }

  private func answer(_ option: NessaPermission.Option, saying words: String? = nil) {
    guard sending == nil else { return }
    NessaKeyboard.dismiss()
    sending = option
    Task {
      switch await onAnswer(option) {
      case .failed(let words):
        sending = nil
        failure = words
      // The card goes; it must not look open again before it has.
      case .taken: if let words { onSay?(words) }
      }
    }
  }
}

extension View {
  /// Says that an answer didn't get through, over the review that still waits.
  func answerFailureAlert(_ failure: Binding<String?>) -> some View {
    alert(
      "Your answer wasn’t sent",
      isPresented: Binding(
        get: { failure.wrappedValue != nil }, set: { if !$0 { failure.wrappedValue = nil } })
    ) {
      Button("OK") { failure.wrappedValue = nil }
    } message: {
      Text(failure.wrappedValue ?? "")
    }
  }
}
