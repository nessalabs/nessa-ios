import NessaDesignSystem
import SwiftUI

/// A waiting permission review, answered in place: a plain question, exactly what would happen,
/// and the answers. In a chat it stands alone; in the Agents view it also names the chat it
/// waits in, and that name opens the chat.
struct PermissionCard: View {
  /// The chat it waits in, its channel (nil in the default one), optional Mac label when 2+ Macs
  /// are present, and how to open it.
  struct Source {
    let chatName: String
    let channelName: String?
    var macName: String? = nil
    let onOpen: () -> Void
  }
  let permission: NessaPermission
  var source: Source? = nil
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
  @Environment(\.dynamicTypeSize) private var textSize
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    let request = ApprovalRequest(permission)
    VStack(alignment: .leading, spacing: StepsStyle.cardGap) {
      if let source { chatName(source) }
      AskTitle(title: request.title, detail: request.detail)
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
      if !request.commits.isEmpty { commits(request) }
      if permission.push != nil, let changes {
        ChangedFilesRow(changes: changes, onCard: true, open: openChanges)
      }
      answers(request)
    }
    .askCard()
    .answerFailureAlert($failure)
  }

  private func chatName(_ source: Source) -> some View {
    Button(action: source.onOpen) {
      HStack(spacing: NessaSpacing.xs) {
        Text(source.chatName).lineLimit(1)
          .frame(maxWidth: .infinity, alignment: .leading)
        if let channelName = source.channelName { Text(channelName).lineLimit(1) }
        if let macName = source.macName { MacSourceLabel(name: macName) }
        NessaIcon(.chevronRight, size: StepsStyle.lineChevron)
      }
      .font(StepsStyle.line)
      .foregroundStyle(WorkStyle.quietInk)
      .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
    .accessibilityHint("Opens the chat")
  }

  private func commits(_ request: ApprovalRequest) -> some View {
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

  private func answers(_ request: ApprovalRequest) -> some View {
    VStack(spacing: NessaSpacing.xs) {
      if saying, let deny = request.deny {
        AskField(prompt: "What should happen instead?", text: $why, startsFocused: true)
        Button(sending == nil ? "Deny and send" : "Sending…") { answer(deny, saying: why) }
          .buttonStyle(WorkButtonStyle(primary: true))
          .disabled(why.allSatisfy(\.isWhitespace))
        AskQuietButton(title: "Back") { turn(saying: false) }
      } else {
        // Text too large for two buttons side by side stacks them, the likelier one first.
        let sideBySide = !textSize.isAccessibilitySize
        let layout =
          sideBySide
          ? AnyLayout(HStackLayout(spacing: NessaSpacing.xs))
          : AnyLayout(VStackLayout(spacing: NessaSpacing.xs))
        layout {
          if sideBySide, let deny = request.deny { button(deny, "Deny", primary: false) }
          if let allow = request.allow { button(allow, "Allow once", primary: true) }
          if !sideBySide, let deny = request.deny { button(deny, "Deny", primary: false) }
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
      let answer = await onAnswer(option)
      sending = nil
      switch answer {
      case .failed(let words): failure = words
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
