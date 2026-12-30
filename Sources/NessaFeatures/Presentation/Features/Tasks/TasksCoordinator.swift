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
    let isLoading = gateways.activeDestinations.contains { $0.tasks.phase == .loading }
    let canCreate = gateways.activeDestinations.contains { $0.tasks.abilities.contains(.create) }

    TasksScreen(
      groups: groups,
      searchQuery: $filter.query,
      filters: filters(options),
      isLoading: isLoading,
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
        onClose: { showingNewTask = false },
        onSubmit: { submitNewTask() }
      )
      .presentationBackground(NessaColor.ground)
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
        options: options.priorities.map { .init(id: "\($0)", title: $0.displayTitle) },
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
        uniqueKeysWithValues: owner.store.conversations.map { ($0.id, $0) }
      )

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
    let choices: [TaskFilterChoice<GatewayItemID>] = gateways.projects
      .flatMap(\.channels)
      .map { item in
        TaskFilterChoice(
          id: GatewayItemID(gateway: item.gateway, raw: item.value.channelId),
          title: item.value.name
        )
      }
    newTaskForm = NewTaskFormValue(
      projectID: filter.projectID ?? choices.first?.id,
      projects: choices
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
        onOpenTask(GatewayItemID(gateway: owner.gateway, raw: created.id))
      } else {
        createError = owner.tasks.error ?? "Couldn’t create task."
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
    let names = TaskNames(store: store)
    let rawDetail = tasks.details[taskID]
    let task = rawDetail?.task ?? tasks.task(taskID)
    let detailValue: TaskDetailValue? = task.map { task in
      let activity: [TaskActivityValue] = (rawDetail?.entries ?? []).compactMap { entry in
        switch entry.content {
        case .comment(let body, _):
          return TaskActivityValue(
            id: entry.id,
            author: entry.author.isAgent ? names.thread(entry.author.id) : "You",
            body: body,
            age: ArtifactCopy.age(entry.atMs)
          )
        case .event(let event):
          return TaskActivityValue(
            id: entry.id,
            author: entry.author.isAgent ? names.thread(entry.author.id) : "Activity",
            body: event.change.rawValue,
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
        canChangeStatus: NessaTaskStatus.allCases.contains {
          $0 != task.status && tasks.canMove(task, to: $0)
        },
        canChangePriority: tasks.abilities.contains(.setPriority),
        canComment: tasks.abilities.contains(.comment),
        activity: activity
      )
    }

    TaskDetailScreen(
      detail: detailValue,
      errorMessage: tasks.detailErrors[taskID],
      isLoading: detailValue == nil && tasks.detailErrors[taskID] == nil,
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
          Task {
            _ = await tasks.comment(body, on: taskID, author: NessaTaskActor(kind: .person, id: "me"))
          }
        }
      )
    )
    .task(id: taskID) {
      await tasks.loadDetail(taskID)
    }
  }
}
