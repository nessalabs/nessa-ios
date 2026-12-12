import NessaDesignSystem
import SwiftUI

/// A task's timeline: changes as quiet single grey lines, comments as plain text under their
/// author. Tabs over it pick comments alone or every change as well.
struct TaskActivity: View {
  let entries: [NessaTaskEntry]
  let names: TaskNames
  /// Comments still being sent, drawn dimmed.
  let sending: Set<String>
  let moreEntries: Bool
  /// Kept for this visit to the page only.
  @State private var filter = NessaTaskActivityFilter.initial

  var body: some View {
    let shown = filter.entries(entries)
    VStack(alignment: .leading, spacing: 0) {
      NessaUnderlineTabs(
        NessaTaskActivityFilter.allCases.map {
          .init(id: $0, title: $0.title, count: $0 == .comments ? commentCount : nil)
        }, selection: $filter
      )
      .padding(.bottom, TasksStyle.activityHeaderBottom)
      .accessibilityElement(children: .contain)
      .accessibilityLabel("Activity")
      if moreEntries {
        Text("Earlier activity is on your Mac.")
          .font(TasksStyle.event)
          .foregroundStyle(TasksStyle.eventInk)
          .padding(.vertical, TasksStyle.eventVertical)
      }
      if shown.isEmpty {
        Text(filter.emptyText)
          .font(TasksStyle.event)
          .foregroundStyle(TasksStyle.eventInk)
          .padding(.vertical, TasksStyle.eventVertical)
      }
      ForEach(shown) { entry in
        switch entry.content {
        case .event(let event):
          eventLine(entry, event: event)
        case .comment(let body, let cut):
          comment(entry, body: cut ? body + "…" : body)
            .opacity(sending.contains(entry.id) ? TasksStyle.pendingOpacity : 1)
        }
      }
    }
  }

  private var commentCount: Int { entries.lazy.filter(\.isComment).count }

  private func eventLine(_ entry: NessaTaskEntry, event: NessaTaskEvent) -> some View {
    let name = names.actor(entry.author)
    let summary = event.summary(name: names.thread)
    return HStack(alignment: .firstTextBaseline, spacing: NessaSpacing.xs) {
      Group {
        if let status = event.status {
          NessaStatusGlyph(status.glyph, size: TasksStyle.glyphSmall)
        } else {
          TaskActorAvatar(actor: entry.author, size: TasksStyle.eventAvatar)
        }
      }
      .frame(width: TasksStyle.eventGlyphSlot)
      .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
      (Text(name).foregroundStyle(TasksStyle.eventNameInk).fontWeight(.medium)
        + Text(" \(summary)").foregroundStyle(TasksStyle.eventInk))
        .frame(maxWidth: .infinity, alignment: .leading)
      Text(RelativeAge.short(sinceMs: entry.atMs)).foregroundStyle(TasksStyle.timeInk)
    }
    .font(TasksStyle.event)
    .padding(.vertical, TasksStyle.eventVertical)
    .accessibilityElement(children: .combine)
  }

  private func comment(_ entry: NessaTaskEntry, body: String) -> some View {
    VStack(alignment: .leading, spacing: TasksStyle.commentBodyGap) {
      HStack(spacing: NessaSpacing.xs) {
        TaskActorAvatar(actor: entry.author, size: TasksStyle.commentAvatar)
        Text(names.actor(entry.author))
          .font(TasksStyle.commentName)
          .foregroundStyle(MessagesStyle.foreground)
        if entry.author.isAgent {
          Text("agent").font(TasksStyle.agentTag).foregroundStyle(TasksStyle.agentTagInk)
        }
        Spacer(minLength: 0)
        Text(sending.contains(entry.id) ? "Sending…" : RelativeAge.short(sinceMs: entry.atMs))
          .font(TasksStyle.commentTime)
          .foregroundStyle(TasksStyle.timeInk)
      }
      Text(LocalizedStringKey(body))
        .font(TasksStyle.commentBody)
        .foregroundStyle(TasksStyle.commentInk)
        .lineSpacing(TasksStyle.commentLineSpacing)
        .textSelection(.enabled)
        .padding(.leading, TasksStyle.commentIndent)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(.vertical, TasksStyle.commentVertical)
    .accessibilityElement(children: .combine)
  }
}

/// The comment field pinned under a task: the person's disc, the field, and a send button
/// once there is something to send.
struct TaskCommentBar: View {
  @Binding var text: String
  let sending: Bool
  let onSend: () -> Void
  @FocusState private var focused: Bool

  var body: some View {
    let ready = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !sending
    HStack(alignment: .bottom, spacing: NessaSpacing.sm) {
      NessaProfileDisc(size: TasksStyle.composerAvatar)
        .padding(.bottom, (TasksStyle.composerHeight - TasksStyle.composerAvatar) / 2)
      TextField("Leave a comment…", text: $text, axis: .vertical)
        .font(MessagesStyle.preview)
        .foregroundStyle(MessagesStyle.foreground)
        .lineLimit(1...5)
        .focused($focused)
        .padding(.vertical, NessaSpacing.sm)
        .frame(minHeight: TasksStyle.composerHeight)
      if ready {
        Button(action: onSend) {
          NessaIcon(.send, size: TasksStyle.accessoryIcon, weight: NessaIconStyle.stroke * 1.4)
            .foregroundStyle(MessagesStyle.background)
            .frame(width: TasksStyle.composerSend, height: TasksStyle.composerSend)
            .background(MessagesStyle.foreground, in: Circle())
        }
        .buttonStyle(.nessaPress)
        .padding(.bottom, (TasksStyle.composerHeight - TasksStyle.composerSend) / 2)
        .accessibilityLabel("Post comment")
        .transition(.scale.combined(with: .opacity))
      }
    }
    .padding(.leading, NessaSpacing.xs)
    .padding(.trailing, NessaSpacing.xs)
    .messagesComposerSurface()
    .animation(NessaMotion.morph, value: ready)
    .padding(.horizontal, NessaSpacing.sm)
    .padding(.bottom, NessaSpacing.xs)
  }
}
