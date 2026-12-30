import NessaDesignSystem
import SwiftUI

/// Coordinates the top-level Tasks tab: reads tasks across all filtered computers from
/// ``GatewaysViewModel``, applies multi-criteria filtering and incremental paging, and hands
/// plain values and closures to ``TasksScreen`` and ``NewTaskScreen``.
struct TasksCoordinator: View {
  let gateways: GatewaysViewModel
  var selectedTaskID: GatewayItemID? = nil
  let onOpenTask: (GatewayItemID) -> Void

  @State private var filter = TaskFilterState()
  @State private var pageLimits: [NessaTaskStatus: Int] = [:]
  @State private var showingNewTask = false
  @State private var newTaskForm = NewTaskFormValue()
  @State private var creatingTask = false
  @State private var createError: String?

  private static let pageStep = 20

  var body: some View {
    let allTasks = collectTasks()
    let options = TasksFeedBuilder.filterOptions(from: allTasks)
    let filtered = TasksFeedBuilder.filter(allTasks, using: filter)
    let groups = TasksFeedBuilder.groupByStatus(
      filtered,
      pageLimits: pageLimits,
      defaultPageSize: Self.pageStep
    )
    let shown = gateways.activeDestinations.filter { gateways.shownFilter.shows($0.gateway) }
    let canCreate = shown.contains { $0.tasks.abilities.contains(.create) }

    TasksScreen(
      groups: groups,
      searchQuery: $filter.query,
      filters: filters(options),
      reach: .of(shown.map { ($0.store.connected, $0.tasks.phase) }),
      canCreateTask: canCreate,
      actions: TasksActions(
        openTask: onOpenTask,
        refresh: {
          gateways.refreshTaskCounts()
          await gateways.refreshAll()
        },
        clearFilters: {
          filter = TaskFilterState()
        },
        openNewTask: {
          prepareNewTaskForm()
          showingNewTask = true
        },
        loadMore: { status in
          let current = pageLimits[status] ?? Self.pageStep
          pageLimits[status] = current + Self.pageStep
        }
      )
    )
    .sheet(isPresented: $showingNewTask) {
      NewTaskScreen(
        form: $newTaskForm,
        isSubmitting: creatingTask,
        errorMessage: createError,
        onClose: { if !creatingTask { showingNewTask = false } },
        onSubmit: { submitNewTask() }
      )
      .presentationBackground(NessaColor.ground)
      // What was written, and why it wasn't made, would be gone with the sheet.
      .interactiveDismissDisabled(creatingTask)
    }
  }

  private func filters(_ options: TaskFilterOptions) -> [NessaFilterSection] {
    [
      NessaFilterSection(
        "Project", all: "Every project",
        options: options.projects.map { .init(id: $0.id.token, title: $0.title) },
        selection: Binding(
          get: { filter.projectID?.token },
          set: { id in filter.projectID = options.projects.first { $0.id.token == id }?.id })),
      NessaFilterSection(
        "Agent", all: "Every agent", options: options.agents.map { .init(id: $0, title: $0) },
        selection: $filter.agentName),
      NessaFilterSection(
        "Priority", all: "Every priority",
        options: options.priorities.map { .init(id: "\($0)", title: $0.title) },
        selection: Binding(
          get: { filter.priority.map { "\($0)" } },
          set: { id in filter.priority = options.priorities.first { "\($0)" == id } })),
    ]
  }

  private func collectTasks() -> [TaskCardValue] {
    let activeFilter = gateways.shownFilter
    let destinations = gateways.activeDestinations.filter { activeFilter.shows($0.gateway) }

    var values: [TaskCardValue] = []
    for owner in destinations {
      let names = TaskNames(store: owner.store)
      let conversationsByID = Dictionary(
        owner.store.conversations.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

      for task in owner.tasks.board.tasks.values {
        let taskID = GatewayItemID(gateway: owner.gateway, raw: task.id)
        let projectID = GatewayItemID(gateway: owner.gateway, raw: task.projectID)
        let leadConversation = task.leadThreadID.flatMap { conversationsByID[$0] }
        let agentName = task.leadThreadID.flatMap(names.agent) ?? task.leadThreadID.map(names.thread)
        let doing: String? = {
          guard task.status == .working || task.status == .review else { return nil }
          if let preview = leadConversation?.preview, !preview.isEmpty { return preview }
          return nil
        }()
        let progress: NessaProgressRing.Mode? = {
          guard task.leadThreadID != nil else { return nil }
          if task.status == .working { return .indeterminate }
          if task.status == .done { return .determinate(1) }
          return nil
        }()

        values.append(
          TaskCardValue(
            id: taskID,
            number: task.number,
            title: task.title,
            doing: doing,
            status: task.status,
            priority: task.priority,
            projectID: projectID,
            projectName: names.project(task.projectID),
            agentName: agentName,
            progress: progress,
            updatedAtMs: task.updatedAtMs,
            isSelected: taskID == selectedTaskID
          )
        )
      }
    }
    return values
  }

  private func prepareNewTaskForm() {
    createError = nil
    let owners = gateways.activeDestinations.filter {
      gateways.shownFilter.shows($0.gateway) && $0.tasks.abilities.contains(.create)
    }
    let choices = owners.flatMap { owner in
      let computer = gateways.showsComputerLabels ? gateways.label(for: owner.gateway) : nil
      return ([.noProject] + owner.store.channels).map { project in
        TaskFilterChoice(
          id: GatewayItemID(gateway: owner.gateway, raw: project.channelId),
          title: [project.name, computer].compactMap(\.self).joined(separator: " · ")
        )
      }
    }
    newTaskForm = NewTaskFormValue(
      projectID: NewTaskFormValue.starting(
        among: choices, filtered: filter.projectID, lastUsed: gateways.lastUsedComputer),
      projects: choices,
      backlogComputers: Set(
        owners.filter { $0.tasks.abilities.contains(.setStatus) }.map(\.gateway))
    )
  }

  private func submitNewTask() {
    guard let projectID = newTaskForm.projectID,
      let owner = gateways.destination(for: projectID.gateway)
    else { return }

    let draft = NessaTaskDraft(
      projectID: projectID.raw,
      title: newTaskForm.title.trimmingCharacters(in: .whitespacesAndNewlines),
      description: newTaskForm.description.trimmingCharacters(in: .whitespacesAndNewlines),
      status: newTaskForm.status,
      priority: newTaskForm.priority
    )
    creatingTask = true
    createError = nil
    Task {
      let created = await owner.tasks.create(draft)
      creatingTask = false
      if let created {
        showingNewTask = false
        gateways.setLastUsedComputer(owner.gateway)
        onOpenTask(GatewayItemID(gateway: owner.gateway, raw: created.id))
      } else {
        createError = owner.tasks.error ?? "Couldn’t create task."
        // Said in the sheet, so not again on the next task's page.
        owner.tasks.error = nil
      }
    }
  }
}

/// Coordinates ``TaskDetailScreen`` for one task on a specific gateway.
struct TaskDetailCoordinator: View {
  let tasks: TasksViewModel
  let store: MessagesViewModel
  let gateway: GatewayID
  let taskID: String
  var computerName: String? = nil
  var onBack: (() -> Void)? = nil
  let onOpenChat: (String) -> Void

  var body: some View {
    screen
      .task(id: Reading(task: taskID, ready: ready, canRead: tasks.abilities.contains(.read))) {
        if ready { await tasks.loadDetail(taskID) }
      }
  }

  private struct Reading: Hashable {
    let task: String
    let ready: Bool
    /// Said after `ready` by a computer that couldn't before.
    let canRead: Bool
  }

  /// The computer is there and has said what it can do with tasks.
  private var ready: Bool {
    store.connected && (!tasks.abilities.isEmpty || tasks.phase == .unsupported)
  }

  /// Why the task, or some of it, isn't shown.
  private var trouble: String? {
    guard store.connected else {
      return tasks.details[taskID] == nil ? TaskCopy.disconnected : nil
    }
    return ready ? tasks.detailErrors[taskID] : nil
  }

  private var screen: some View {
    let names = TaskNames(store: store)
    let rawDetail = tasks.details[taskID]
    let task = rawDetail?.task ?? tasks.task(taskID)
    let detailValue: TaskDetailValue? = task.map { task in
      let activity: [TaskActivityValue] = (rawDetail?.entries ?? []).compactMap { entry in
        let author = entry.author.kind == .person ? "You" : names.actor(entry.author)
        switch entry.content {
        case .comment(let body, let cut):
          return TaskActivityValue(
            id: entry.id,
            author: author,
            body: cut ? body + "\n\n*The rest is on your computer.*" : body,
            age: ArtifactCopy.age(entry.atMs)
          )
        case .event(let event):
          return TaskActivityValue(
            id: entry.id,
            author: author,
            body: event.summary(name: names.thread),
            age: ArtifactCopy.age(entry.atMs)
          )
        }
      }
      return TaskDetailValue(
        id: GatewayItemID(gateway: gateway, raw: task.id),
        number: task.number,
        title: task.title,
        description: rawDetail?.description ?? "",
        status: task.status,
        priority: task.priority,
        projectName: names.project(task.projectID),
        computerName: computerName,
        agentName: task.leadThreadID.flatMap(names.agent),
        leadChatID: task.leadThreadID,
        labels: task.labels,
        moves: NessaTaskStatus.menuOrder.filter {
          $0 != task.status && tasks.canMove(task, to: $0)
        },
        canChangePriority: tasks.abilities.contains(.setPriority),
        canComment: tasks.abilities.contains(.comment),
        activity: activity,
        descriptionCut: rawDetail?.descriptionCut ?? false,
        earlierActivity: rawDetail?.moreEntries ?? false
      )
    }

    return TaskDetailScreen(
      detail: detailValue,
      errorMessage: trouble,
      isLoading: detailValue == nil && trouble == nil,
      actions: TaskDetailActions(
        back: onBack,
        changeStatus: { status in
          Task { await tasks.setStatus(status, of: taskID) }
        },
        changePriority: { priority in
          Task { await tasks.setPriority(priority, of: taskID) }
        },
        openChat: onOpenChat,
        postComment: { body in
          await tasks.comment(body, on: taskID, author: NessaTaskActor(kind: .person, id: "me"))
        }
      )
    )
  }
}
