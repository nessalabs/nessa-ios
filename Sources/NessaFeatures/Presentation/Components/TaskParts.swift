import NessaDesignSystem
import SwiftUI

extension NessaTaskStatus {
  var glyph: NessaStatusGlyph.Kind {
    switch self {
    case .backlog: .backlog
    case .todo: .todo
    case .working: .working
    case .review: .review
    case .done: .done
    case .canceled: .canceled
    }
  }
  /// The statuses a menu offers, in board order.
  static let menuOrder: [NessaTaskStatus] = [.backlog, .todo, .working, .review, .done, .canceled]
}

extension NessaTaskPriority {
  var glyph: NessaPriorityGlyph.Kind {
    switch self {
    case .none: .none
    case .urgent: .urgent
    case .high: .high
    case .medium: .medium
    case .low: .low
    }
  }
}

/// What the task screens call projects, conversations and people.
struct TaskNames {
  let project: (String) -> String
  let thread: (String) -> String
  /// The gateway's name for a chat's agent.
  let agent: (String) -> String?

  @MainActor init(store: MessagesViewModel) {
    let channels = store.channels
    project = { id in
      channels.first { $0.channelId == id }?.name
        ?? (id == NessaChannel.defaultID ? NessaChannel.noProject.name : "Project")
    }
    thread = { id in
      // A project's coordinator chat leads under that name; any other thread by its agent.
      channels.contains { $0.coordinatorConversationId == id }
        ? "Coordinator" : store.agentName(for: id)
    }
    agent = { store.knownAgent(for: $0) }
  }

  init(
    project: @escaping (String) -> String, thread: @escaping (String) -> String,
    agent: @escaping (String) -> String? = { _ in nil }
  ) {
    self.project = project
    self.thread = thread
    self.agent = agent
  }

  func actor(_ actor: NessaTaskActor) -> String {
    switch actor.kind {
    case .person: "you"
    case .thread: thread(actor.id)
    case .tracker: actor.id == "github" ? "GitHub" : actor.id
    case .other: "Someone"
    }
  }
}

/// Who did something: the person's own disc, or the agent's tile.
struct TaskActorAvatar: View {
  let actor: NessaTaskActor
  let names: TaskNames
  let size: CGFloat

  var body: some View {
    switch actor.kind {
    case .person: NessaProfileDisc(size: size)
    case .thread:
      if let agent = names.agent(actor.id) {
        NessaAgentTile(agent: agent, size: size)
      } else {
        NessaGraphiteDisc(.symbol("cpu"), size: size)
      }
    case .tracker: NessaGraphiteDisc(.symbol("arrow.triangle.branch"), size: size)
    case .other: NessaGraphiteDisc(.symbol("person"), size: size)
    }
  }
}

/// How a task's reference reads on screen: `#n` (`#…` while it is being made), or
/// `Studio · #n` when a computer label is supplied (2+ computers).
enum TaskReference {
  static func text(for task: NessaTask, computerLabel: String?) -> String {
    let base = task.number == 0 ? "#…" : task.reference
    guard let computerLabel, !computerLabel.isEmpty else { return base }
    return "\(computerLabel) · \(base)"
  }
}

/// One task of the list: its title, and under it what tells it apart and who leads it.
struct TaskCard: View {
  let task: NessaTask
  let names: TaskNames
  /// The computer it is on, where the list doesn't say it above the card.
  var computerLabel: String? = nil
  /// Named where the list holds more than one project.
  var projectName: String? = nil
  /// The task is open beside the list.
  var chosen = false

  var body: some View {
    ListCard(
      title: task.title,
      facts: [TaskReference.text(for: task, computerLabel: computerLabel)]
        + [projectName].compactMap(\.self) + task.labels,
      updatedAtMs: task.updatedAtMs, chosen: chosen
    ) {
      if task.priority != .none { NessaPriorityGlyph(task.priority.glyph) }
      if let lead = task.leadThreadID {
        TaskActorAvatar(
          actor: .init(kind: .thread, id: lead), names: names, size: TasksStyle.avatar)
      }
    }
    .opacity(task.number == 0 ? TasksStyle.pendingOpacity : 1)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(accessibilityText)
    .accessibilityAddTraits(chosen ? .isSelected : [])
  }

  private var accessibilityText: String {
    var parts: [String] = []
    if let computerLabel { parts.append(computerLabel) }
    parts.append(task.number == 0 ? "New" : "Task \(task.number)")
    parts.append(task.title)
    if let projectName { parts.append(projectName) }
    parts.append(task.status.title)
    if task.priority != .none { parts.append(task.priority.title) }
    parts += task.labels
    return parts.joined(separator: ", ")
  }
}

/// A status group's header: its glyph, its name and how many it holds.
struct TaskGroupHeader: View {
  let status: NessaTaskStatus
  let count: Int

  var body: some View {
    HStack(spacing: TasksStyle.trailingGap) {
      NessaStatusGlyph(status.glyph)
      Text(status.title).foregroundStyle(TasksStyle.groupInk)
      Text(count, format: .number).foregroundStyle(TasksStyle.groupCountInk)
      Spacer(minLength: 0)
    }
    .font(TasksStyle.groupTitle)
    .padding(.horizontal, TasksStyle.headerInset)
    .padding(.top, TasksStyle.groupTop)
    .padding(.bottom, TasksStyle.groupBottom)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isHeader)
  }
}

/// The menus that set a task's status and priority, under whatever shows them.
struct TaskStatusMenu<Shown: View>: View {
  let status: NessaTaskStatus
  /// The statuses the menu offers; one the person can't reach from here is shown disabled.
  var statuses = NessaTaskStatus.menuOrder
  var canMove: (NessaTaskStatus) -> Bool = { _ in true }
  let onStatus: (NessaTaskStatus) -> Void
  @ViewBuilder let shown: Shown

  var body: some View {
    Menu {
      ForEach(statuses, id: \.self) { option in
        Button { onStatus(option) } label: { MenuChoice(option.title, chosen: option == status) }
          .disabled(option != status && !canMove(option))
      }
    } label: {
      shown
    }
    .accessibilityLabel("Status, \(status.title)")
  }
}

struct TaskPriorityMenu<Shown: View>: View {
  let priority: NessaTaskPriority
  let onPriority: (NessaTaskPriority) -> Void
  @ViewBuilder let shown: Shown

  var body: some View {
    Menu {
      ForEach(NessaTaskPriority.menuOrder, id: \.self) { option in
        Button { onPriority(option) } label: {
          MenuChoice(option.title, chosen: option == priority)
        }
      }
    } label: {
      shown
    }
    .accessibilityLabel("Priority, \(priority.title)")
  }
}

/// What a new task is given, in one row under its title.
struct TaskDraftChips: View {
  @Binding var draft: NessaTaskDraft
  let statuses: [NessaTaskStatus]
  let onAddLabel: () -> Void

  var body: some View {
    ScrollView(.horizontal) {
      HStack(spacing: TasksStyle.chipSpacing) {
        TaskStatusMenu(status: draft.status, statuses: statuses, onStatus: { draft.status = $0 }) {
          NessaPropertyChip(draft.status.title) {
            NessaStatusGlyph(draft.status.glyph, size: TasksStyle.glyphSmall)
          }
        }
        TaskPriorityMenu(priority: draft.priority, onPriority: { draft.priority = $0 }) {
          NessaPropertyChip(draft.priority == .none ? "Priority" : draft.priority.title) {
            NessaPriorityGlyph(draft.priority.glyph, size: TasksStyle.glyphSmall)
          }
        }
        ForEach(draft.labels, id: \.self) { label in
          NessaPropertyChip(label) { NessaLabelDot() }
        }
        Button(action: onAddLabel) { NessaPropertyChip("+ Label", quiet: true) }
          .buttonStyle(.nessaPress)
      }
      .padding(.horizontal, MessagesStyle.horizontal)
    }
    .scrollIndicators(.hidden)
    .menuIndicator(.hidden)
    .buttonStyle(.plain)
    .tint(MessagesStyle.foreground)
  }
}

/// One property on a task's page: its mark, its name and its value, with a chevron where a tap
/// changes it.
struct TaskPropertyRow<Mark: View>: View {
  let name: String
  let value: String
  var opens = false
  @ViewBuilder let mark: Mark
  @Environment(\.dynamicTypeSize) private var textSize

  var body: some View {
    HStack(spacing: TasksStyle.propertyGap) {
      mark.frame(width: TasksStyle.propertyMark)
      Text(name).foregroundStyle(TasksStyle.cardFactsInk)
        .frame(width: textSize.isAccessibilitySize ? nil : TasksStyle.propertyName, alignment: .leading)
      Text(value).foregroundStyle(TasksStyle.cardTitleInk)
        .lineLimit(textSize.isAccessibilitySize ? 2 : 1)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
      if opens {
        NessaIcon(.chevronDown, size: TasksStyle.propertyChevron)
          .foregroundStyle(TasksStyle.cardFactsInk)
      }
    }
    .font(TasksStyle.property)
    .frame(minHeight: TasksStyle.propertyHeight)
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
  }
}

/// A menu item, checked when it is the current choice.
struct MenuChoice: View {
  let title: String
  let chosen: Bool
  init(_ title: String, chosen: Bool) {
    self.title = title
    self.chosen = chosen
  }
  var body: some View {
    if chosen { Label(title, systemImage: "checkmark") } else { Text(title) }
  }
}
