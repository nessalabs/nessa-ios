import NessaDesignSystem
import SwiftUI

/// A new task: its project, a title, the same property chips a task's page shows, then room
/// to describe it in Markdown.
struct NewTaskSheet: View {
  let projects: [NessaChannel]
  let names: TaskNames
  /// The computer the task goes to, changeable before creating; `nil` with one computer or
  /// inside one project's Tasks.
  let computerChooser: ComputerChooserChip?
  /// The statuses a new task can start in: Backlog only where the Mac lets the phone park it.
  let statuses: [NessaTaskStatus]
  let onCreate: (NessaTaskDraft) -> Void
  @State private var draft: NessaTaskDraft
  @State private var addingLabel = false
  @State private var newLabel = ""
  @FocusState private var focus: Field?
  @Environment(\.dismiss) private var dismiss
  private enum Field { case title, description }

  init(
    projects: [NessaChannel], projectID: String, names: TaskNames,
    computerChooser: ComputerChooserChip? = nil,
    statuses: [NessaTaskStatus] = [.backlog, .todo],
    onCreate: @escaping (NessaTaskDraft) -> Void
  ) {
    self.projects = projects
    self.names = names
    self.computerChooser = computerChooser
    self.statuses = statuses
    self.onCreate = onCreate
    _draft = State(initialValue: NessaTaskDraft(projectID: projectID))
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      header
      if let computerChooser {
        HStack(spacing: TasksStyle.chipSpacing) {
          computerChooser
          Spacer(minLength: 0)
        }
        .padding(.horizontal, MessagesStyle.horizontal)
        .padding(.top, NessaSpacing.sm)
      }
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          TextField("Task title", text: $draft.title, axis: .vertical)
            .font(TasksStyle.sheetTitle)
            .tracking(TasksStyle.titleTracking)
            .foregroundStyle(MessagesStyle.foreground)
            .focused($focus, equals: .title)
            .submitLabel(.next)
            .onSubmit { focus = .description }
            .padding(.horizontal, MessagesStyle.horizontal)
            .padding(.top, NessaSpacing.lg)
            .padding(.bottom, NessaSpacing.sm)
          TaskPropertyChips(
            status: draft.status, priority: draft.priority, lead: nil, labels: draft.labels,
            names: names, statuses: statuses, canMove: { _ in true },
            onStatus: { draft.status = $0 }, onPriority: { draft.priority = $0 },
            drafting: true, onAddLabel: { addingLabel = true })
          TextField("Describe the task", text: $draft.description, axis: .vertical)
            .font(TasksStyle.sheetBody)
            .lineSpacing(NessaDocumentStyle.lineSpacing)
            .foregroundStyle(NessaDocumentStyle.bodyInk)
            .focused($focus, equals: .description)
            .padding(.horizontal, MessagesStyle.horizontal)
            .padding(.top, NessaSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
      .scrollDismissesKeyboard(.interactively)
    }
    // Rides on the keyboard: a sheet has no navigation bar for a keyboard toolbar.
    .safeAreaInset(edge: .bottom, spacing: 0) {
      if focus != nil { accessories }
    }
    .onAppear { focus = .title }
    // Another computer was chosen: keep what was typed, but only its projects and statuses.
    .onChange(of: projects.map(\.channelId)) { _, ids in
      if !ids.contains(draft.projectID), let first = ids.first { draft.projectID = first }
    }
    .onChange(of: statuses) { _, allowed in
      if !allowed.contains(draft.status), let fallback = allowed.last { draft.status = fallback }
    }
    .alert("Add a label", isPresented: $addingLabel) {
      TextField("Label", text: $newLabel)
      Button("Add") { addLabel() }
      Button("Cancel", role: .cancel) { newLabel = "" }
    }
  }

  private var header: some View {
    HStack {
      Button { dismiss() } label: {
        NessaIcon(.close, size: TasksStyle.accessoryIcon)
          .foregroundStyle(MessagesStyle.foreground)
          .frame(width: TasksStyle.sheetClose, height: TasksStyle.sheetClose)
          .background(TasksStyle.chipFill, in: Circle())
      }
      .buttonStyle(.nessaPress)
      .accessibilityLabel("Close")
      Spacer(minLength: NessaSpacing.xs)
      projectPicker
      Spacer(minLength: NessaSpacing.xs)
      Button {
        onCreate(draft)
      } label: {
        Text("Create")
          .font(TasksStyle.createFont)
          .foregroundStyle(MessagesStyle.background)
          .padding(.horizontal, NessaSpacing.sm)
          .frame(minHeight: TasksStyle.createHeight)
          .background(MessagesStyle.foreground, in: Capsule())
      }
      .buttonStyle(.nessaPress)
      .disabled(!draft.canCreate)
      .opacity(draft.canCreate ? 1 : NessaMotion.disabledOpacity)
    }
    .padding(.horizontal, NessaSpacing.md)
    .padding(.top, NessaSpacing.lg)
  }

  private var projectPicker: some View {
    Menu {
      ForEach(projects) { project in
        Button { draft.projectID = project.channelId } label: {
          MenuChoice(project.name, chosen: project.channelId == draft.projectID)
        }
      }
    } label: {
      HStack(spacing: TasksStyle.chipGap) {
        NessaProjectMark()
        Text(names.project(draft.projectID)).lineLimit(1)
        NessaIcon(.chevronDown, size: TasksStyle.glyphSmall)
          .foregroundStyle(TasksStyle.crumbInk)
      }
      .font(TasksStyle.chip)
      .foregroundStyle(TasksStyle.chipInk)
      .padding(.horizontal, NessaSpacing.sm)
      .frame(minHeight: TasksStyle.pickerHeight)
      .background(TasksStyle.chipFill, in: Capsule())
      .overlay(Capsule().strokeBorder(TasksStyle.chipRim, lineWidth: TasksStyle.chipRimWidth))
    }
    .menuIndicator(.hidden)
    .accessibilityLabel("Project, \(names.project(draft.projectID))")
  }

  /// Markdown shortcuts over the keyboard while describing the task.
  private var accessories: some View {
    HStack(spacing: NessaSpacing.xxs) {
      accessory("list.bullet", label: "Bulleted list") { insert("- ") }
      accessory("checklist", label: "Checklist item") { insert("- [ ] ") }
      accessory("textformat.size", label: "Heading") { insert("### ") }
      Spacer()
      Button("Done") { focus = nil }
        .font(TasksStyle.createFont)
        .foregroundStyle(MessagesStyle.foreground)
        .padding(.horizontal, NessaSpacing.sm)
    }
    .padding(.horizontal, NessaSpacing.xs)
    .frame(height: TasksStyle.accessoryHeight)
    .overlay(alignment: .top) {
      Rectangle().fill(TasksStyle.divider).frame(height: SettingsStyle.dividerHeight)
    }
    .background(MessagesStyle.background)
  }

  /// One Markdown shortcut; it writes into the description, where the cursor goes with it.
  private func accessory(_ symbol: String, label: String, action: @escaping () -> Void)
    -> some View
  {
    Button {
      action()
      focus = .description
    } label: {
      Image(systemName: symbol)
        .font(MessagesStyle.pinControlIcon)
        .foregroundStyle(MessagesStyle.secondary)
        .frame(width: TasksStyle.accessoryHeight, height: TasksStyle.accessoryHeight)
    }
    .buttonStyle(.nessaPress)
    .accessibilityLabel(label)
  }

  /// Starts a new line with `marker`.
  private func insert(_ marker: String) {
    let text = draft.description
    draft.description = text.isEmpty || text.hasSuffix("\n") ? text + marker : text + "\n" + marker
  }

  private func addLabel() {
    let label = newLabel.trimmingCharacters(in: .whitespacesAndNewlines)
    newLabel = ""
    // The gateway counts a label's length in UTF-8 bytes.
    guard !label.isEmpty, label.utf8.count <= 64, !draft.labels.contains(label),
      draft.labels.count < 16
    else { return }
    draft.labels.append(label)
  }
}
