import NessaDesignSystem
import SwiftUI

/// Every task across filtered computers, or one project's: a stage chosen in the filter menu
/// (Active, Backlog, Done, All, with counts), cards grouped by
/// computer (when showing All across 2+ computers) and status, search and filters in the bar,
/// and a round button to add one.
struct TasksView: View {
  var gateways: GatewaysViewModel
  /// One gateway-qualified project to scope to, or `nil` for all projects across filtered computers.
  let project: GatewayItemID?
  let onOpen: (GatewayItemID) -> Void
  /// Shown inside another page (a project's Tasks tab), which keeps its own title.
  let embedded: Bool
  /// Shown, rather than kept alive out of sight behind its host's other tab (which keeps its
  /// tab, search and filters): only a shown list puts its buttons in the bar, offers New task
  /// or raises an error.
  let active: Bool
  /// The task open beside the list on an opened Duo.
  let shown: GatewayItemID?
  @State private var newTask: NewTaskModel
  @State private var tab: NessaTaskTab = .active
  @State private var query = ""
  @State private var searching = false
  @State private var projectFilter: GatewayItemID?
  @State private var priorityFilter: NessaTaskPriority?
  @State private var isVisible = false
  @FocusState private var searchFocused: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  init(
    gateways: GatewaysViewModel,
    project: GatewayItemID?,
    embedded: Bool = false,
    active: Bool = true,
    shown: GatewayItemID? = nil,
    onOpen: @escaping (GatewayItemID) -> Void
  ) {
    self.gateways = gateways
    self.project = project
    self.embedded = embedded
    self.active = active
    self.shown = shown
    self.onOpen = onOpen
    _newTask = State(initialValue: NewTaskModel(gateways: gateways, fixedGateway: project?.gateway))
  }

  private var effectiveFilter: ComputerFilter {
    if let project { return .one(project.gateway) }
    if let projectFilter { return .one(projectFilter.gateway) }
    return gateways.shownFilter
  }

  private var effectiveProjectID: String? {
    project?.raw ?? projectFilter?.raw
  }

  private var scopedDestinations: [GatewaysViewModel.Destination] {
    if let project {
      return gateways.destination(for: project.gateway).map { [$0] } ?? []
    }
    let filter = effectiveFilter
    return gateways.activeDestinations.filter { filter.shows($0.gateway) }
  }

  private var barTitle: String {
    guard let project else { return "Tasks" }
    if let store = gateways.store(for: project.gateway) {
      return "\(TaskNames(store: store).project(project.raw)) tasks"
    }
    return "Tasks"
  }

  var body: some View {
    let boards = gateways.tasks
    let filter = effectiveFilter
    let counts = boards.counts(projectID: effectiveProjectID, filter: filter)
    let sectionComputers = project == nil ? gateways.computers : []
    let sections = boards.sections(
      tab: tab, query: query, projectID: effectiveProjectID, priority: priorityFilter,
      computers: sectionComputers, filter: filter)
    let showComputerInReference = gateways.showsComputerSwitcher
    let pendingError =
      isVisible && active ? gateways.taskError(for: project?.gateway, filter: filter) : nil

    ScrollView {
      LazyVStack(alignment: .leading, spacing: 0) {
        if searching { searchField.padding(.top, NessaSpacing.sm) }
        ForEach(offlineNotices, id: \.self) { message in
          notice(message).padding(.top, NessaSpacing.sm)
        }
        if sections.isEmpty {
          emptyState
        } else {
          ForEach(sections) { section in
            if section.headed, let computer = section.computer {
              MacGroupHeader(computer: computer, horizontalPadding: TasksStyle.headerInset)
            }
            ForEach(section.groups) { group in
              TaskGroupHeader(status: group.status, count: group.tasks.count)
              ForEach(group.tasks) { item in
                Button { onOpen(item.id) } label: {
                  TaskCard(
                    task: item.value, names: names(at: item.gateway),
                    computerLabel: showComputerInReference && !section.headed
                      ? gateways.label(for: item.gateway) : nil,
                    projectName: projectName(of: item), chosen: item.id == shown)
                }
                .buttonStyle(NessaPressStyle(scale: MessagesStyle.headerPressScale))
                .disabled(item.value.number == 0)
                .contextMenu { quickActions(item) }
                .padding(.horizontal, TasksStyle.gutter)
                .padding(.bottom, TasksStyle.cardSpacing)
              }
            }
          }
        }
      }
      .padding(.bottom, embedded ? 0 : NessaSpacing.xl)
    }
    .scrollDismissesKeyboard(.interactively)
    .messagesScrollEdges()
    .messagesAmbientGround()
    .onAppear { isVisible = true }
    .onDisappear { isVisible = false }
    .onChange(of: gateways.shownFilter) { _, newFilter in
      newTask.target.picked = nil
      if let projectFilter, !newFilter.shows(projectFilter.gateway) {
        self.projectFilter = nil
      }
    }
    // Asking for a computer or opening the new-task sheet puts the search keyboard away.
    .nessaDismissesKeyboard(onChangeOf: newTask.asking)
    .nessaDismissesKeyboard(onChangeOf: newTask.sheetDestination != nil)
    .confirmationDialog(
      "Choose a computer",
      isPresented: Binding(
        get: { newTask.asking },
        set: { if !$0 { newTask.cancelAsk() } }
      ),
      titleVisibility: .visible
    ) {
      ForEach(gateways.computers) { computer in
        let status = ComputerDisplay.nonConnectedStatus(computer.status)
        let title = status.map { "\(computer.label) (\($0))" } ?? computer.label
        Button(title) {
          _ = newTask.choose(computer.gatewayID)
        }
        .disabled(!newTask.canCreate(on: computer.gatewayID))
      }
      Button("Cancel", role: .cancel) { newTask.cancelAsk() }
    } message: {
      // The chosen computer can't take it: say why, and let another be picked.
      if let reason = newTask.blockedReason { Text(reason) }
    }
    .sheet(
      isPresented: Binding(
        get: { newTask.sheetDestination != nil },
        set: { if !$0 { newTask.sheetDestination = nil } }
      )
    ) {
      if let destination = newTask.sheetDestination {
        let targetProjects = projects(for: destination)
        let initialProject = initialProjectID(for: destination)
        NewTaskSheet(
          projects: targetProjects,
          projectID: initialProject,
          names: TaskNames(store: destination.store),
          computerChooser: newTask.canChooseComputer
            ? ComputerChooserChip(
              computers: gateways.computers,
              selected: gateways.computers.first { $0.gatewayID == destination.gateway },
              isEnabled: { newTask.canCreate(on: $0.gatewayID) },
              onChoose: { newTask.switchSheet(to: $0.gatewayID) })
            : nil,
          statuses: destination.tasks.abilities.contains(.setStatus) ? [.backlog, .todo] : [.todo]
        ) { draft in
          newTask.sheetDestination = nil
          // The new task shows where it lands.
          if !tab.holds(draft.status) { tab = draft.status == .backlog ? .backlog : .active }
          Task { await newTask.create(draft, on: destination) }
        }
        .presentationDragIndicator(.visible)
        .presentationBackground(MessagesStyle.background)
      }
    }
    .alert(
      "Tasks",
      isPresented: Binding(
        get: { pendingError != nil },
        set: { if !$0, let err = pendingError { gateways.clearTaskError(for: err.gatewayID) } }
      )
    ) {
      Button("OK") {
        if let err = pendingError { gateways.clearTaskError(for: err.gatewayID) }
      }
    } message: {
      Text(pendingError?.message ?? "")
    }
    .ownNavigationTitle(embedded ? nil : "Tasks")
    .toolbar {
      if !embedded { BarTitle(barTitle) }
      if active {
        ToolbarItemGroup(placement: .automatic) {
          if project == nil && gateways.showsComputerSwitcher {
            ComputerFilterMenu(gateways: gateways, font: MessagesStyle.preview)
          }
          Button {
            withAnimation(reduceMotion ? nil : NessaMotion.standard()) {
              searching.toggle()
              if searching { searchFocused = true } else { query = "" }
            }
          } label: {
            NessaIcon(.search, size: MessagesStyle.rowIcon)
              .foregroundStyle(searching ? NessaColor.accentInk : MessagesStyle.foreground)
          }
          .buttonStyle(.nessaPress)
          .accessibilityLabel(searching ? "Close search" : "Search tasks")
          filterMenu(counts: counts)
          if newTask.canCreate {
            Button { _ = newTask.start() } label: {
              NessaIcon(.compose, size: MessagesStyle.rowIcon)
                .foregroundStyle(MessagesStyle.foreground)
            }
            .buttonStyle(.nessaPress)
            .accessibilityLabel("New task")
          }
        }
      }
    }
  }

  /// The project a card names, where the list shows more than one.
  private func names(at gateway: GatewayID) -> TaskNames {
    gateways.store(for: gateway).map { TaskNames(store: $0) }
      ?? TaskNames(project: { _ in "Project" }, thread: { _ in "Agent" })
  }

  private func projectName(of item: GatewayItem<NessaTask>) -> String? {
    guard effectiveProjectID == nil, item.value.projectID != NessaChannel.defaultID else {
      return nil
    }
    return gateways.store(for: item.gateway)?.channels
      .first { $0.channelId == item.value.projectID }?.name
  }

  private func projects(for destination: GatewaysViewModel.Destination) -> [NessaChannel] {
    [.noProject] + destination.store.channels
  }

  private func initialProjectID(for destination: GatewaysViewModel.Destination) -> String {
    if let project, project.gateway == destination.gateway {
      return project.raw
    }
    if let projectFilter, projectFilter.gateway == destination.gateway {
      return projectFilter.raw
    }
    return NessaChannel.defaultID
  }

  private var filterProjects: [GatewayItem<NessaChannel>] {
    let destinations =
      project == nil ? gateways.filteredActiveDestinations : scopedDestinations
    var items: [GatewayItem<NessaChannel>] = []
    for destination in destinations {
      for channel in projects(for: destination) {
        items.append(GatewayItem(gateway: destination.gateway, value: channel))
      }
    }
    return items
  }

  /// The one place to choose which tasks show (Active, Backlog, Done, All, with counts), then
  /// the other filters.
  private func filterMenu(counts: [NessaTaskTab: Int]) -> some View {
    let active = TaskTabChoice.filtering(
      tab: tab, otherFilters: priorityFilter != nil || projectFilter != nil)
    let showLabels = gateways.showsComputerLabels
    return Menu {
      Section {
        ForEach(TaskTabChoice.choices(counts: counts, selected: tab)) { choice in
          Button {
            withAnimation(reduceMotion ? nil : NessaMotion.standard()) { tab = choice.tab }
          } label: {
            MenuChoice(choice.title, chosen: choice.chosen)
          }
        }
      }
      Divider()
      if project == nil {
        Section("Project") {
          Button { projectFilter = nil } label: {
            MenuChoice("All projects", chosen: projectFilter == nil)
          }
          ForEach(filterProjects) { item in
            let title =
              showLabels
              ? (gateways.label(for: item.gateway).map { "\($0) · \(item.value.name)" }
                ?? item.value.name)
              : item.value.name
            Button { projectFilter = item.id } label: {
              MenuChoice(title, chosen: projectFilter == item.id)
            }
          }
        }
      }
      Section("Priority") {
        Button { priorityFilter = nil } label: {
          MenuChoice("Any priority", chosen: priorityFilter == nil)
        }
        ForEach(NessaTaskPriority.menuOrder, id: \.self) { priority in
          Button { priorityFilter = priority } label: {
            MenuChoice(priority.title, chosen: priorityFilter == priority)
          }
        }
      }
    } label: {
      NessaIcon(.filter, size: MessagesStyle.rowIcon)
        .foregroundStyle(active ? NessaColor.accentInk : MessagesStyle.foreground)
    }
    .menuIndicator(.hidden)
    .accessibilityLabel(active ? "Filter, showing \(tab.title), on" : "Filter, showing \(tab.title)")
  }

  @ViewBuilder private func quickActions(_ item: GatewayItem<NessaTask>) -> some View {
    if let ownerTasks = gateways.tasks(for: item.gateway) {
      let task = item.value
      Section("Status") {
        ForEach(NessaTaskStatus.menuOrder, id: \.self) { status in
          if ownerTasks.canMove(task, to: status) {
            Button(status.title) { Task { await ownerTasks.setStatus(status, of: task.id) } }
          }
        }
      }
      Section("Priority") {
        ForEach(NessaTaskPriority.menuOrder, id: \.self) { priority in
          if priority != task.priority, ownerTasks.abilities.contains(.setPriority) {
            Button(priority.title) { Task { await ownerTasks.setPriority(priority, of: task.id) } }
          }
        }
      }
    }
  }

  private var offlineNotices: [String] {
    let showLabels = gateways.showsComputerLabels
    return scopedDestinations.compactMap { destination in
      guard case .offline(let message) = destination.tasks.phase, !destination.tasks.board.isEmpty,
        destination.store.connected || destination.store.linkWait.stage != .brief
      else { return nil }
      if showLabels, let label = gateways.label(for: destination.gateway) {
        return "\(label): \(message)"
      }
      return message
    }
  }

  private var searchField: some View {
    HStack(spacing: NessaSpacing.xs) {
      NessaIcon(.search, size: MessagesStyle.rowIcon).foregroundStyle(MessagesStyle.secondary)
      TextField("Search by title or #number", text: $query)
        .font(MessagesStyle.preview)
        .foregroundStyle(MessagesStyle.foreground)
        .focused($searchFocused)
        .submitLabel(.search)
        .autocorrectionDisabled()
      if !query.isEmpty {
        Button { query = "" } label: {
          NessaIcon(.close, size: MessagesStyle.rowIcon).foregroundStyle(MessagesStyle.secondary)
        }
        .buttonStyle(.nessaPress)
        .accessibilityLabel("Clear search")
      }
    }
    .padding(.horizontal, NessaSpacing.sm)
    .frame(minHeight: MessagesStyle.controlHeight)
    .nessaCard()
    .padding(.horizontal, TasksStyle.gutter)
  }

  private func notice(_ message: String) -> some View {
    HStack(spacing: NessaSpacing.xs) {
      NessaPresenceDot(.reconnecting)
      Text(message).font(TasksStyle.event).foregroundStyle(MessagesStyle.secondary)
    }
    .padding(.horizontal, TasksStyle.gutter)
  }

  @ViewBuilder private var emptyState: some View {
    let destinations = scopedDestinations
    let anyConnected = destinations.contains { $0.store.connected }
    let anyAvailable = destinations.contains { $0.tasks.available }
    let allUnsupported = !destinations.isEmpty && destinations.allSatisfy { $0.tasks.phase == .unsupported }
    let anyLoading = destinations.contains {
      $0.store.connected && ($0.tasks.phase == .loading || ($0.tasks.phase == .idle && $0.tasks.board.isEmpty))
    }
    let firstOffline: String? = destinations.compactMap { destination in
      if case .offline(let message) = destination.tasks.phase, destination.tasks.board.isEmpty {
        return message
      }
      return nil
    }.first
    let boardsEmpty = destinations.allSatisfy { $0.tasks.board.isEmpty }

    VStack(spacing: NessaSpacing.sm) {
      if allUnsupported {
        emptyText("Tasks aren't on your Mac yet.", TaskCopy.unsupported)
      } else if !anyConnected, boardsEmpty,
        destinations.contains(where: { $0.store.linkWait.stage == .brief && ($0.store.busy || $0.store.reconnecting)
        })
      {
        ProgressView().tint(MessagesStyle.secondary)
      } else if !anyConnected, boardsEmpty {
        emptyText("Tasks live on your Mac.", "Connect to your Mac to see them here.")
      } else if !anyAvailable {
        emptyText("Tasks live on your Mac.", TaskCopy.unsupported)
      } else if anyLoading {
        ProgressView().tint(MessagesStyle.secondary)
      } else if let message = firstOffline, boardsEmpty {
        emptyText("Tasks aren't available right now.", message)
      } else if !query.isEmpty {
        emptyText("No tasks match “\(query)”.", nil)
      } else {
        emptyText(emptyTitle, nil)
      }
    }
    .frame(maxWidth: .infinity)
    .padding(.top, NessaSpacing.xl * 2)
    .padding(.horizontal, MessagesStyle.horizontal)
  }

  private var emptyTitle: String {
    switch tab {
    case .active: "Nothing in progress."
    case .backlog: "The backlog is empty."
    case .done: "Nothing finished lately."
    case .all: "No tasks yet."
    }
  }

  private func emptyText(_ title: String, _ detail: String?) -> some View {
    VStack(spacing: NessaSpacing.xxs) {
      Text(title).font(MessagesStyle.title).foregroundStyle(MessagesStyle.foreground)
      if let detail {
        Text(detail).font(MessagesStyle.preview).foregroundStyle(MessagesStyle.secondary)
      }
    }
    .multilineTextAlignment(.center)
  }
}

extension View {
  /// The page's navigation title, or none at all for a view shown inside another page, so the
  /// host's title stands.
  @ViewBuilder fileprivate func ownNavigationTitle(_ title: String?) -> some View {
    if let title {
      navigationTitle(title).nessaInlineNavigationTitle()
    } else {
      self
    }
  }
}
