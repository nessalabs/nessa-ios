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
  }

  init(project: @escaping (String) -> String, thread: @escaping (String) -> String) {
    self.project = project
    self.thread = thread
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

/// A person's or an agent's small disc: the person's own, or a graphite chip for an agent.
struct TaskActorAvatar: View {
  let actor: NessaTaskActor
  let size: CGFloat

  var body: some View {
    switch actor.kind {
    case .person: NessaProfileDisc(size: size)
    case .thread: NessaGraphiteDisc(.symbol("cpu"), size: size)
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

/// One task of the list: its whole title, and under it what tells it apart and who leads it.
struct TaskCard: View {
  let task: NessaTask
  /// The computer it is on, where the list doesn't say it above the card.
  var computerLabel: String? = nil
  /// Named where the list holds more than one project.
  var projectName: String? = nil
  /// The task is open beside the list.
  var chosen = false
  @Environment(\.dynamicTypeSize) private var textSize

  var body: some View {
    VStack(alignment: .leading, spacing: TasksStyle.cardGap) {
      Text(task.title)
        .font(TasksStyle.cardTitle)
        .foregroundStyle(TasksStyle.cardTitleInk)
        .multilineTextAlignment(.leading)
        .lineLimit(textSize.isAccessibilitySize ? 6 : 3)
      HStack(spacing: TasksStyle.trailingGap) {
        quietLine
          .font(TasksStyle.cardFacts)
          .foregroundStyle(TasksStyle.cardFactsInk)
          .frame(maxWidth: .infinity, alignment: .leading)
        if task.priority != .none { NessaPriorityGlyph(task.priority.glyph) }
        if let lead = task.leadThreadID {
          TaskActorAvatar(actor: .init(kind: .thread, id: lead), size: TasksStyle.avatar)
        }
      }
      // With a lead or without, every card's last line has one height.
      .frame(minHeight: TasksStyle.avatar)
    }
    .padding(.horizontal, TasksStyle.cardHorizontal)
    .padding(.vertical, TasksStyle.cardVertical)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(chosen ? TasksStyle.cardChosenFill : TasksStyle.cardFill, in: shape)
    .contentShape(shape)
    #if os(iOS)
      .contentShape(.contextMenuPreview, shape)
    #endif
    .opacity(task.number == 0 ? TasksStyle.pendingOpacity : 1)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(accessibilityText)
    .accessibilityAddTraits(chosen ? .isSelected : [])
  }

  private var shape: RoundedRectangle {
    RoundedRectangle(cornerRadius: TasksStyle.cardRadius, style: .continuous)
  }

  /// On one line the labels give way before the age does.
  @ViewBuilder private var quietLine: some View {
    let facts = ([TaskReference.text(for: task, computerLabel: computerLabel)]
      + [projectName].compactMap(\.self) + task.labels).joined(separator: ", ")
    let age = ", " + RelativeAge.short(sinceMs: task.updatedAtMs)
    if textSize.isAccessibilitySize {
      Text(facts + age).lineLimit(3).multilineTextAlignment(.leading)
    } else {
      HStack(spacing: 0) {
        Text(facts).lineLimit(1)
        Text(age).fixedSize()
      }
    }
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

/// One horizontally scrolling line of a task's properties under its title. Status and
/// priority open a menu to change them; a draft also offers what it doesn't have yet.
struct TaskPropertyChips: View {
  let status: NessaTaskStatus
  let priority: NessaTaskPriority
  let lead: NessaTaskActor?
  let labels: [String]
  let names: TaskNames
  /// The statuses the menu offers; one the person can't reach from here is shown disabled.
  let statuses: [NessaTaskStatus]
  let canMove: (NessaTaskStatus) -> Bool
  /// The connected Mac lets the phone change priorities.
  var canSetPriority = true
  let onStatus: (NessaTaskStatus) -> Void
  let onPriority: (NessaTaskPriority) -> Void
  /// A draft shows "+ Lead" and "+ Label" for what it can still be given.
  var drafting = false
  var onAddLabel: (() -> Void)? = nil

  var body: some View {
    ScrollView(.horizontal) {
      HStack(spacing: TasksStyle.chipSpacing) {
        Menu {
          ForEach(statuses, id: \.self) { option in
            Button { onStatus(option) } label: { MenuChoice(option.title, chosen: option == status) }
            .disabled(option != status && !canMove(option))
          }
        } label: {
          NessaPropertyChip(status.title) { NessaStatusGlyph(status.glyph, size: TasksStyle.glyphSmall) }
        }
        .accessibilityLabel("Status, \(status.title)")
        Menu {
          ForEach(NessaTaskPriority.menuOrder, id: \.self) { option in
            Button { onPriority(option) } label: {
              MenuChoice(option.title, chosen: option == priority)
            }
          }
        } label: {
          NessaPropertyChip(priority == .none && drafting ? "Priority" : priority.title) {
            NessaPriorityGlyph(priority.glyph, size: TasksStyle.glyphSmall)
          }
        }
        .disabled(!canSetPriority)
        .accessibilityLabel("Priority, \(priority.title)")
        if let lead {
          NessaPropertyChip(names.actor(lead)) { TaskActorAvatar(actor: lead, size: TasksStyle.chipAvatar) }
        } else if drafting {
          NessaPropertyChip("+ Lead", quiet: true)
        }
        ForEach(labels, id: \.self) { label in
          NessaPropertyChip(label) { NessaLabelDot() }
        }
        if let onAddLabel {
          Button(action: onAddLabel) { NessaPropertyChip("+ Label", quiet: true) }
            .buttonStyle(.nessaPress)
        }
      }
      .padding(.horizontal, MessagesStyle.horizontal)
    }
    .scrollIndicators(.hidden)
    .menuIndicator(.hidden)
    .buttonStyle(.plain)
    .tint(MessagesStyle.foreground)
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
