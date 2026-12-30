import NessaDesignSystem
import SwiftUI

/// One turn of a chat: the person's message, then what the agent said and did in the order it
/// happened, and what it does now.
struct ChatTurnView<Foot: View>: View {
  let turn: NessaTurn
  let conversationID: String
  let store: MessagesViewModel
  let replies: ConversationReplies
  /// The agent is on this turn, or starts it next: a message waiting behind another shows
  /// nothing being done.
  let answering: Bool
  /// It goes on only once the person answers, so nothing is being done now.
  let waiting: Bool
  /// The message a link asked for, in this turn or another.
  var sought: ChatAddress.Turn? = nil
  let reply: (MessageReply) -> Void
  let open: (StepRun) -> Void
  /// What stands between the turn's last words and what the agent does now.
  @ViewBuilder let foot: Foot

  var body: some View {
    let entries = turn.entries
    VStack(spacing: StepsStyle.gap) {
      if let caption = store.retryCaption(turn.id, in: conversationID) {
        RetryCaptionLine(caption: caption)
      }
      said(by: turn)
      ForEach(entries) { entry in
        switch entry {
        case .message(let fragment):
          if let said = replies.message(fragment.id) { message(said) }
        case .steps(let run):
          if let summary = run.summary ?? (turn.awaitsReply ? nil : run.running?.words) {
            StepRunLine(summary: summary) { open(run) }.transition(.opacity)
          }
        case .joined(let turn):
          // It was in the chat already, below what the agent does now: it moves, it doesn't
          // arrive.
          said(by: turn).transition(.offset(y: StepsStyle.gap))
        }
      }
      foot
      if turn.awaitsReply, answering, !waiting {
        if let (run, step) = Self.now(entries) {
          StepNowLine(
            words: step.words,
            since: step.startedAtMs.flatMap { store.phoneTime($0, in: conversationID) }
          ) { open(run) }
          .id(step.id)
          .transition(.opacity)
        } else {
          // A new typing bubble per reply: it steps aside as the reply lands with its text
          // already in it, never as an empty bubble waiting for its words, and the next one
          // grows in beneath it.
          TypingIndicator()
            .id("\(turn.id)#\(entries.count)")
            .transition(MessagesStyle.typingTransition)
        }
      }
      if turn.stopped {
        Text("Stopped").font(MessagesStyle.caption).foregroundStyle(WorkStyle.quietInk)
          .transition(.opacity)
      }
      if let error = turn.error {
        Text(error).font(MessagesStyle.caption).foregroundStyle(MessagesStyle.danger)
      }
    }
  }

  /// The person's side of a turn, or what stands there where another chat wrote it.
  @ViewBuilder private func said(by turn: NessaTurn) -> some View {
    if let report = turn.report {
      ChatLine(before: "Agent report from ", chat: report.chat, after: " \(report.outcome.verb)")
        .frame(maxWidth: .infinity)
        .modifier(SoughtMark(on: soughtMessage != nil && soughtMessage == firstSaid(in: turn)))
    } else {
      if let source = turn.agent {
        ChatLine(before: "Sent by an agent in ", chat: source.sessionId)
          .frame(maxWidth: .infinity, alignment: .trailing)
      }
      ForEach(replies.messages(in: turn.id).filter(\.outgoing)) { message($0) }
    }
  }

  private func firstSaid(in turn: NessaTurn) -> String? {
    replies.messages(in: turn.id).first(where: \.outgoing)?.id
  }

  /// The message sought here. A turn with only one side has it there, whichever was asked for.
  private var soughtMessage: String? {
    guard let sought, turn.holds(sought.id) else { return nil }
    let asked = ([turn] + turn.joined).first { $0.executions.contains(sought.id) }
      .flatMap(firstSaid)
    let answered = replies.messages(in: turn.id).first { !$0.outgoing }?.id
    return sought.reply ? answered ?? asked : asked ?? answered
  }

  private func message(_ message: ConversationMessage) -> some View {
    ConversationMessageView(
      message: message, conversationID: conversationID, store: store,
      parent: replies.parent(of: message), replyCount: replies.count(for: message.id),
      arrivesWithTurn: true, onReply: reply, onOpenThread: reply
    )
    .modifier(SoughtMark(on: message.id == soughtMessage))
  }

  /// The step being taken now, and the run it is in.
  static func now(_ entries: [TurnEntry]) -> (run: StepRun, step: ChatStep)? {
    for entry in entries.reversed() {
      if case .steps(let run) = entry, let step = run.running { return (run, step) }
    }
    return nil
  }

  /// What the turn shows, by name: a change in it is something arriving or leaving, while text
  /// that only grows changes nothing.
  static func shape(_ turn: NessaTurn, answering: Bool) -> [String] {
    let entries = turn.entries
    var names = entries.map(\.id)
    if turn.stopped { names.append(turn.id + ":stopped") }
    if turn.awaitsReply, answering { names.append(now(entries)?.step.id ?? turn.id + ":typing") }
    return names
  }
}
