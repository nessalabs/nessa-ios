import NessaDesignSystem
import SwiftUI

/// One task: where it is in the bar, its title and properties, its description in Markdown,
/// then its activity, with a comment field pinned under it.
struct TaskDetailView: View {
  var tasks: TasksViewModel
  var store: MessagesViewModel
  let taskID: String
  /// Owning computer label when 2 or more computers are present; `nil` otherwise.
  var computerLabel: String? = nil
  let onOpenChat: (String) -> Void
  @State private var draft = ""
  @State private var posting = false

  var body: some View {
    let names = TaskNames(store: store)
    let detail = tasks.details[taskID]
    let shown = detail?.task ?? tasks.task(taskID)
    Group {
      if let task = shown {
        content(task, detail: detail, names: names)
      } else if let error = tasks.detailErrors[taskID] {
        unavailable(error)
      } else {
        ProgressView().tint(MessagesStyle.secondary)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .messagesAmbientGround()
    .task(id: taskID) { await tasks.loadDetail(taskID) }
    // Named for the back button's history menu; the bar says which task it is.
    .navigationTitle(NessaScreenTitle.task(shown))
    .nessaInlineNavigationTitle()
    .toolbar {
      BarTitle(
        shown.map { $0.number == 0 ? "New task" : "Task \($0.number)" } ?? "Task",
        detail: shown.map {
          [names.project($0.projectID), computerLabel].compactMap(\.self).joined(separator: ", ")
        })
      if let task = shown {
        ToolbarItem(placement: .automatic) { moreMenu(task) }
      }
    }
    .alert(
      "Tasks",
      isPresented: Binding(
        get: { tasks.error != nil }, set: { if !$0 { tasks.error = nil } })
    ) {
      Button("OK") { tasks.error = nil }
    } message: {
      Text(tasks.error ?? "")
    }
  }

  private func content(_ task: NessaTask, detail: NessaTaskDetail?, names: TaskNames)
    -> some View
  {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        Text(task.title)
          .font(TasksStyle.title)
          .tracking(TasksStyle.titleTracking)
          .foregroundStyle(MessagesStyle.foreground)
          .textSelection(.enabled)
          .padding(.horizontal, MessagesStyle.horizontal)
          .padding(.top, TasksStyle.detailTitleTop)
          .padding(.bottom, TasksStyle.detailTitleBottom)
        properties(task, names: names)
          .padding(.horizontal, MessagesStyle.horizontal)
        if let lead = task.leadThreadID {
          chatLink(lead)
            .padding(.horizontal, MessagesStyle.horizontal)
            .padding(.top, TasksStyle.detailTitleBottom)
        }
        description(detail)
          .padding(.horizontal, MessagesStyle.horizontal)
        Rectangle().fill(TasksStyle.divider).frame(height: SettingsStyle.dividerHeight)
          .padding(.horizontal, MessagesStyle.horizontal)
          .padding(.top, TasksStyle.detailDividerTop)
        if let detail {
          TaskActivity(
            entries: detail.entries, names: names, sending: tasks.sendingComments,
            moreEntries: detail.moreEntries
          )
          .padding(.horizontal, MessagesStyle.horizontal)
          .padding(.top, TasksStyle.detailActivityTop)
        }
      }
      .padding(.bottom, NessaSpacing.xl)
    }
    .scrollDismissesKeyboard(.interactively)
    .messagesScrollEdges()
    .messagesBar(edge: .bottom) {
      if tasks.abilities.contains(.comment) {
        TaskCommentBar(text: $draft, sending: posting) { post(on: task.id) }
      }
    }
  }

  private func properties(_ task: NessaTask, names: TaskNames) -> some View {
    let canPrioritize = tasks.abilities.contains(.setPriority)
    let canMove = NessaTaskStatus.menuOrder.contains {
      $0 != task.status && tasks.canMove(task, to: $0)
    }
    return VStack(spacing: 0) {
      TaskStatusMenu(
        status: task.status, canMove: { tasks.canMove(task, to: $0) },
        onStatus: { status in Task { await tasks.setStatus(status, of: task.id) } }
      ) {
        TaskPropertyRow(name: "Status", value: task.status.title, opens: canMove) {
          NessaStatusGlyph(task.status.glyph)
        }
      }
      .disabled(!canMove)
      TaskPriorityMenu(
        priority: task.priority,
        onPriority: { priority in Task { await tasks.setPriority(priority, of: task.id) } }
      ) {
        TaskPropertyRow(name: "Priority", value: task.priority.title, opens: canPrioritize) {
          NessaPriorityGlyph(task.priority.glyph)
        }
      }
      .disabled(!canPrioritize)
      if let lead = task.leadThreadID.map({ NessaTaskActor(kind: .thread, id: $0) }) {
        TaskPropertyRow(name: "Lead", value: names.actor(lead)) {
          TaskActorAvatar(actor: lead, names: names, size: TasksStyle.propertyMark)
        }
      }
      if !task.labels.isEmpty {
        TaskPropertyRow(name: "Labels", value: task.labels.joined(separator: ", ")) {
          NessaLabelDot()
        }
      }
    }
    .menuIndicator(.hidden)
    .buttonStyle(.plain)
    .tint(MessagesStyle.foreground)
  }

  private func chatLink(_ chat: String) -> some View {
    Button { onOpenChat(chat) } label: {
      HStack(spacing: TasksStyle.propertyGap) {
        NessaIcon(.chat, size: TasksStyle.propertyMark).foregroundStyle(TasksStyle.cardFactsInk)
        Text("Open the chat").font(TasksStyle.property.weight(.semibold))
          .foregroundStyle(TasksStyle.cardTitleInk)
          .frame(maxWidth: .infinity, alignment: .leading)
        NessaIcon(.chevronRight, size: TasksStyle.propertyChevron)
          .foregroundStyle(TasksStyle.cardFactsInk)
      }
      .padding(.horizontal, TasksStyle.cardHorizontal)
      .frame(minHeight: TasksStyle.linkHeight)
      .background(
        TasksStyle.cardFill,
        in: RoundedRectangle(cornerRadius: TasksStyle.cardRadius, style: .continuous)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
  }

  @ViewBuilder private func description(_ detail: NessaTaskDetail?) -> some View {
    if let detail {
      let written = detail.description.contains { !$0.isWhitespace }
      if written || detail.descriptionCut {
        VStack(alignment: .leading, spacing: NessaSpacing.sm) {
          if written {
            MessageMarkdown(detail.description, editorial: true)
              .font(NessaDocumentStyle.body)
              .textSelection(.enabled)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
          if detail.descriptionCut {
            Text("The rest is on your Mac.")
              .font(TasksStyle.event).foregroundStyle(TasksStyle.eventInk)
          }
        }
        .padding(.top, TasksStyle.detailDescriptionTop)
      }
    } else if let error = tasks.detailErrors[taskID] {
      Text(error).font(TasksStyle.event).foregroundStyle(TasksStyle.eventInk)
        .padding(.top, TasksStyle.detailDescriptionTop)
    } else {
      ProgressView().tint(MessagesStyle.secondary).frame(maxWidth: .infinity)
        .padding(.top, TasksStyle.detailDescriptionTop)
    }
  }

  private func moreMenu(_ task: NessaTask) -> some View {
    Menu {
      if tasks.canMove(task, to: .done) {
        Button("Mark done", systemImage: "checkmark.circle") {
          Task { await tasks.setStatus(.done, of: task.id) }
        }
      }
      if tasks.canMove(task, to: .todo), !task.status.isOpen {
        Button("Reopen", systemImage: "arrow.uturn.backward") {
          Task { await tasks.setStatus(.todo, of: task.id) }
        }
      }
      // Only open work is canceled; a done task is reopened first.
      if tasks.canMove(task, to: .canceled) {
        Button("Cancel task", systemImage: "xmark.circle", role: .destructive) {
          Task { await tasks.setStatus(.canceled, of: task.id) }
        }
      }
      // The copy names the task as the Mac does, without this phone's computer label.
      Button("Copy \(task.reference)", systemImage: "number") {
        MessageClipboard.copy("\(task.reference) \(task.title)")
      }
    } label: {
      Image(systemName: "ellipsis")
        .foregroundStyle(MessagesStyle.foreground)
    }
    .menuIndicator(.hidden)
    .accessibilityLabel("More")
  }

  private func unavailable(_ message: String) -> some View {
    VStack(spacing: NessaSpacing.xxs) {
      Text("This task isn't available.")
        .font(MessagesStyle.title).foregroundStyle(MessagesStyle.foreground)
      Text(message).font(MessagesStyle.preview).foregroundStyle(MessagesStyle.secondary)
    }
    .multilineTextAlignment(.center)
    .padding(.horizontal, MessagesStyle.horizontal)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private func post(on id: String) {
    let body = draft
    draft = ""
    posting = true
    Task {
      let posted = await tasks.comment(body, on: id, author: NessaTaskActor(kind: .person, id: "you"))
      posting = false
      // A refused comment goes back in the field, unless the person has started another.
      if !posted && draft.isEmpty { draft = body }
    }
  }
}
