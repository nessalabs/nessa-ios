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
  @State private var draft = ""
  @State private var posting = false

  @Environment(\.columnActions) private var columnActions

  var body: some View {
    let names = TaskNames(store: store)
    let detail = tasks.details[taskID]
    // One task value for the page, its crumb and its title, so the crumb always covers the title.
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
    // Named for the back button's history menu; the bar shows the crumb in its place, or
    // nothing while the task loads, never the title itself.
    .navigationTitle(NessaScreenTitle.task(shown))
    .nessaInlineNavigationTitle()
    .toolbar {
      ColumnBarItem(actions: columnActions)
      if let task = shown {
        ToolbarItem(placement: .principal) { crumb(task, names: names) }
        ToolbarItem(placement: .automatic) { moreMenu(task) }
      } else {
        ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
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
        TaskPropertyChips(
          status: task.status, priority: task.priority,
          lead: task.leadThreadID.map { NessaTaskActor(kind: .thread, id: $0) },
          labels: task.labels, names: names, statuses: NessaTaskStatus.menuOrder,
          canMove: { tasks.canMove(task, to: $0) },
          canSetPriority: tasks.abilities.contains(.setPriority),
          onStatus: { status in Task { await tasks.setStatus(status, of: task.id) } },
          onPriority: { priority in Task { await tasks.setPriority(priority, of: task.id) } })
        description(detail)
          .padding(.horizontal, MessagesStyle.horizontal)
          .padding(.top, TasksStyle.detailDescriptionTop)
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

  @ViewBuilder private func description(_ detail: NessaTaskDetail?) -> some View {
    if let detail {
      VStack(alignment: .leading, spacing: NessaSpacing.sm) {
        if detail.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          Text("No description.")
            .font(NessaDocumentStyle.body)
            .foregroundStyle(TasksStyle.placeholderInk)
        } else {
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
    } else if let error = tasks.detailErrors[taskID] {
      Text(error).font(TasksStyle.event).foregroundStyle(TasksStyle.eventInk)
    } else {
      ProgressView().tint(MessagesStyle.secondary).frame(maxWidth: .infinity)
    }
  }

  private func crumb(_ task: NessaTask, names: TaskNames) -> some View {
    let reference = TaskReference.text(for: task, computerLabel: computerLabel)
    return HStack(spacing: NessaSpacing.xs) {
      HStack(spacing: TasksStyle.chipGap) {
        NessaProjectMark()
        Text(names.project(task.projectID)).foregroundStyle(TasksStyle.crumbProjectInk)
      }
      Text("›").foregroundStyle(TasksStyle.crumbInk)
      Text(reference).foregroundStyle(TasksStyle.crumbInk)
    }
    .font(TasksStyle.crumb)
    .lineLimit(1)
    .accessibilityElement(children: .combine)
    .accessibilityLabel(
      computerLabel.map { "\(names.project(task.projectID)), \($0), task \(task.number)" }
        ?? "\(names.project(task.projectID)), task \(task.number)")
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
