import NessaDesignSystem
import SwiftUI

/// What a chat works on and with: where it runs, what it changed, its pull requests, its agent
/// and what it made. A project's own chat shows the pull requests of the whole project.
struct ChatDetailsSheet: View {
  let title: String
  let chat: String
  let store: MessagesViewModel
  let work: WorkContext?
  /// Nil for a project's own chat, which speaks for more than one branch.
  let branch: String?
  let changes: ChangeList?
  let ofProject: Bool
  @State private var handingOff = false
  @Environment(\.dismiss) private var dismiss
  @Environment(\.nessaClosePanel) private var closePanel

  private var view: NessaConversationView? { store.shownView(chat) }
  private var profile: AgentProfile? {
    let id = view?.runtime?.agent ?? store.agentID(for: chat)
    return store.agentProfiles.first { $0.id == id }
  }
  private var project: NessaChannel? {
    let id = store.projectID(of: chat)
    return store.channels.first { $0.id == id || $0.coordinator == chat }
  }

  var body: some View {
    StepsSheetFrame(title: title) {
      VStack(alignment: .leading, spacing: NessaSpacing.sm) {
        if let error = view?.interactionViewError {
          Text(error).font(WorkStyle.rowDetail).foregroundStyle(WorkStyle.quietInk)
            .padding(.horizontal, WorkStyle.rowInset)
        }
        environment
        if let work, let project, work.work.github != nil, work.work.files != nil {
          ChatPulls(
            context: ProjectPageContext(place: work, project: project, active: true),
            branch: branch, all: ofProject, open: open)
        }
        agent
        if let made = view?.artifacts, !made.isEmpty { outputs(made.reversed()) }
      }
      // A row's words start under the sheet's title.
      .padding(.horizontal, -WorkStyle.rowInset)
    }
  }

  private var environment: some View {
    DetailGroup("Environment") {
      choice(
        WorkChoiceRow(
          "Runs on", value: ChatLease.place(view?.lease, computer: work?.computerName),
          icon: .laptop, opens: false))
      if let folder = view?.runtime?.workspace, !folder.isEmpty {
        choice(
          WorkChoiceRow(
            "Folder", value: folder.split(separator: "/").last.map(String.init) ?? folder,
            icon: .folder, opens: false))
      }
      if let branch, !branch.isEmpty {
        choice(WorkChoiceRow("Branch", value: branch, icon: .branch, opens: false))
      }
      if let changes {
        Button { open(.changes(chat: chat)) } label: {
          choice(
            WorkChoiceRow(
              "Changes", value: changes.count == 1 ? "1 file" : "\(changes.count) files",
              icon: .diff, leads: true))
        }
        .buttonStyle(.nessaPress)
      }
    }
  }

  private var agent: some View {
    DetailGroup("Agent") {
      if let starting = work?.work.starting, let profile, let run = view?.run {
        choice(WorkRunChoices(chat: chat, run: run, agent: profile, starting: starting))
      } else {
        let model = view?.runtime?.model ?? profile?.defaultModel
        choice(
          WorkChoiceRow(
            "Agent",
            value: profile.map { profile in
              profile.label(with: profile.models.first { $0.id == model })
            } ?? store.agentName(for: chat),
            icon: .layers, opens: false))
      }
      // Only a project's chat can go to someone else.
      if let work, work.work.handoffs != nil, !store.projectID(of: chat).isEmpty {
        Button { handingOff = true } label: {
          choice(WorkChoiceRow("Hand off", value: "", icon: .handoff, leads: true))
        }
        .buttonStyle(.nessaPress)
        .sheet(isPresented: $handingOff) { HandOffSheet(context: work, chat: chat) }
      }
    }
  }

  private func outputs(_ made: [ChatArtifact]) -> some View {
    FewFirst("Outputs", items: made) { artifact in
      Button { open(.artifact(artifact.id, chat: chat)) } label: {
        WorkRow(artifact.title ?? artifact.name) {
          NessaFileGlyph(
            ArtifactCopy.glyph(.init(fileName: artifact.name, mediaType: artifact.mediaType)),
            size: WorkStyle.rowIcon)
        }
      }
      .buttonStyle(.nessaPress)
      .disabled(work == nil)
    }
  }

  /// A choice's own inset is a little narrower than a row's.
  private func choice(_ row: some View) -> some View {
    row.padding(.horizontal, WorkStyle.rowInset - NessaSpacing.xs)
  }

  private func open(_ place: ProjectPlace) {
    if let closePanel { closePanel() } else { dismiss() }
    work?.open(place)
  }
}

/// The open pull requests a chat is about: those of its branch, or all of its project's.
private struct ChatPulls: View {
  let branch: String?
  let all: Bool
  let open: (ProjectPlace) -> Void
  private let project: String
  @State private var model: GitHubPageModel

  init(
    context: ProjectPageContext, branch: String?, all: Bool,
    open: @escaping (ProjectPlace) -> Void
  ) {
    self.branch = branch
    self.all = all
    self.open = open
    project = context.project.channelId
    _model = State(initialValue: GitHubPageModel(context: context))
  }

  var body: some View {
    let pulls = model.pulls(on: branch, all: all)
    // Something to hang the reading on while there is nothing to show.
    VStack(spacing: 0) {
      if !pulls.isEmpty {
        FewFirst("Pull requests", items: pulls) { pull in
          Button { open(.pull(pull.item, project: project)) } label: {
            WorkRow(pull.title, detail: pull.standing.text, detailInk: pull.standing.tone.ink) {
              NessaIcon(.pull, size: WorkStyle.rowIcon).foregroundStyle(pull.state.ink)
            }
          }
          .buttonStyle(.nessaPress)
        }
        .transition(.opacity)
      }
    }
    .animation(NessaMotion.standard(), value: pulls.isEmpty)
    .task { await model.load() }
  }
}

private struct DetailGroup<Rows: View>: View {
  let title: String
  let rows: Rows
  init(_ title: String, @ViewBuilder rows: () -> Rows) {
    self.title = title
    self.rows = rows()
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      WorkGroupTitle(title)
      rows
    }
  }
}

/// A group's first few, and the rest once asked for.
private struct FewFirst<Item: Identifiable, Row: View>: View {
  let title: String
  let items: [Item]
  @ViewBuilder let row: (Item) -> Row
  @State private var whole = false
  private static var few: Int { 4 }

  init(_ title: String, items: [Item], @ViewBuilder row: @escaping (Item) -> Row) {
    self.title = title
    self.items = items
    self.row = row
  }
  var body: some View {
    // A button for one more row would take that row's place.
    let cut = !whole && items.count > Self.few + 1
    DetailGroup(title) {
      ForEach(cut ? Array(items.prefix(Self.few)) : items) { row($0) }
      if cut {
        Button { whole = true } label: {
          WorkRow("Show all \(items.count)") {
            NessaIcon(.more, size: WorkStyle.rowIcon)
          }
        }
        .buttonStyle(.nessaPress)
      }
    }
  }
}
