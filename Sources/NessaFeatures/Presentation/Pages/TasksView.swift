import NessaDesignSystem
import SwiftUI

/// Every task, or one project's: tabs by stage, rows grouped by status, search and filters in
/// the bar, and a round button to add one.
struct TasksView: View {
  var tasks: TasksViewModel
  var store: MessagesViewModel
  /// The one project shown, or nil for every project.
  let projectID: String?
  let onOpen: (String) -> Void
  @State private var tab: NessaTaskTab = .active
  @State private var query = ""
  @State private var searching = false
  @State private var projectFilter: String?
  @State private var priorityFilter: NessaTaskPriority?
  @State private var creating = false
  @FocusState private var searchFocused: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var scope: String? { projectID ?? projectFilter }

  var body: some View {
    let names = TaskNames(store: store)
    let counts = tasks.counts(projectID: scope)
    let groups = filtered(tasks.groups(tab: tab, query: query, projectID: scope))
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 0) {
        NessaUnderlineTabs(
          NessaTaskTab.allCases.map {
            .init(id: $0, title: $0.title, count: $0 == .all ? nil : counts[$0])
          }, selection: $tab
        )
        .padding(.horizontal, TasksStyle.gutter)
        if searching { searchField.padding(.top, NessaSpacing.sm) }
        if case .offline(let message) = tasks.phase, !tasks.board.isEmpty {
          notice(message).padding(.top, NessaSpacing.sm)
        }
        if groups.isEmpty {
          emptyState(names: names)
        } else {
          ForEach(groups) { group in
            TaskGroupHeader(status: group.status, count: group.tasks.count)
            ForEach(group.tasks) { task in
              Button { onOpen(task.id) } label: { TaskRow(task: task) }
                .buttonStyle(NessaSettingsRowStyle())
                .disabled(task.number == 0)
                .contextMenu { quickActions(task) }
            }
          }
        }
      }
      .padding(.bottom, TasksStyle.fab + NessaSpacing.xl)
    }
    .scrollDismissesKeyboard(.interactively)
    .messagesScrollEdges()
    .messagesAmbientGround()
    .overlay(alignment: .bottomTrailing) {
      if tasks.available, tasks.abilities.contains(.create) {
        NessaFloatingButton(.compose, label: "New task") { creating = true }
          .padding(.trailing, TasksStyle.fabInset)
          .padding(.bottom, TasksStyle.fabInset)
      }
    }
    .nessaDismissesKeyboard(onChangeOf: creating)
    .sheet(isPresented: $creating) {
      NewTaskSheet(
        projects: projects, projectID: scope ?? projects.first?.channelId ?? NessaChannel.defaultID,
        names: names,
        statuses: tasks.abilities.contains(.setStatus) ? [.backlog, .todo] : [.todo]
      ) { draft in
        creating = false
        // The new task shows where it lands.
        if !tab.holds(draft.status) { tab = draft.status == .backlog ? .backlog : .active }
        Task { await tasks.create(draft) }
      }
      .presentationDragIndicator(.visible)
      .presentationBackground(MessagesStyle.background)
    }
    .navigationTitle("Tasks")
    .nessaInlineNavigationTitle()
    .toolbar {
      BarTitle(projectID.map { "\(names.project($0)) tasks" } ?? "Tasks")
      ToolbarItemGroup(placement: .automatic) {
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
        filterMenu(names: names)
      }
    }
  }

  private var projects: [NessaChannel] {
    store.channels.isEmpty
      ? [NessaChannel(channelId: NessaChannel.defaultID, name: "Default", folder: "")]
      : store.channels
  }

  private func filtered(_ groups: [NessaTaskGroup]) -> [NessaTaskGroup] {
    guard let priorityFilter else { return groups }
    return groups.compactMap { group in
      let held = group.tasks.filter { $0.priority == priorityFilter }
      return held.isEmpty ? nil : NessaTaskGroup(status: group.status, tasks: held)
    }
  }

  private func filterMenu(names: TaskNames) -> some View {
    let active = priorityFilter != nil || projectFilter != nil
    return Menu {
      if projectID == nil {
        Section("Project") {
          Button { projectFilter = nil } label: {
            MenuChoice("All projects", chosen: projectFilter == nil)
          }
          ForEach(projects) { project in
            Button { projectFilter = project.channelId } label: {
              MenuChoice(project.name, chosen: projectFilter == project.channelId)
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
    .accessibilityLabel(active ? "Filter, on" : "Filter")
  }

  @ViewBuilder private func quickActions(_ task: NessaTask) -> some View {
    Section("Status") {
      ForEach(NessaTaskStatus.menuOrder, id: \.self) { status in
        if tasks.canMove(task, to: status) {
          Button(status.title) { Task { await tasks.setStatus(status, of: task.id) } }
        }
      }
    }
    Section("Priority") {
      ForEach(NessaTaskPriority.menuOrder, id: \.self) { priority in
        if priority != task.priority, tasks.abilities.contains(.setPriority) {
          Button(priority.title) { Task { await tasks.setPriority(priority, of: task.id) } }
        }
      }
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
    .frame(height: MessagesStyle.controlHeight)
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

  @ViewBuilder private func emptyState(names: TaskNames) -> some View {
    VStack(spacing: NessaSpacing.sm) {
      if tasks.phase == .unsupported {
        emptyText("Tasks aren't on your Mac yet.", TaskCopy.unsupported)
      } else if !store.connected, tasks.board.isEmpty {
        emptyText("Tasks live on your Mac.", "Connect to your Mac to see them here.")
      } else if !tasks.available {
        emptyText("Tasks live on your Mac.", TaskCopy.unsupported)
      } else if tasks.phase == .loading || (tasks.phase == .idle && tasks.board.isEmpty) {
        ProgressView().tint(MessagesStyle.secondary)
      } else if case .offline(let message) = tasks.phase, tasks.board.isEmpty {
        emptyText("Tasks aren't available right now.", message)
      } else if !query.isEmpty {
        emptyText("No tasks match “\(query)”.", nil)
      } else {
        emptyText(
          emptyTitle, tasks.abilities.contains(.create) ? "Tap the pencil to add one." : nil)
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
