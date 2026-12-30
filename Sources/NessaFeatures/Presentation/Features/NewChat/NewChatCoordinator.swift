import NessaDesignSystem
import SwiftUI

/// Coordinator bridging ``WorkContext`` and ``NewChatModel`` to ``NessaNewChatScreen``,
/// remembering the user's last project, agent, computer, and branch choices via `@AppStorage`
/// and `store.startHabits`.
struct NewChatCoordinator: View {
  private let context: WorkContext
  private let onBack: (() -> Void)?
  private let onStart: (GatewayID, WorkStart, String) -> Void

  @AppStorage("nessa.newChat.lastProject") private var lastProjectID = ""
  @AppStorage("nessa.newChat.lastAgent") private var lastAgentID = ""
  @AppStorage("nessa.newChat.lastComputer") private var lastComputerID = ""
  @AppStorage("nessa.newChat.lastBranch") private var lastBranchName = ""

  @State private var gateway: GatewayID
  @State private var model: NewChatModel
  @State private var draft: String
  @State private var errorMessage: String?

  init(
    context: WorkContext,
    project: String? = nil,
    initialDraft: String = "",
    onBack: (() -> Void)? = nil,
    onStart: @escaping (GatewayID, WorkStart, String) -> Void = { _, _, _ in }
  ) {
    self.context = context
    self.onBack = onBack
    self.onStart = onStart
    _gateway = State(initialValue: context.gateway)
    _model = State(
      initialValue: NewChatModel(
        store: context.store,
        starting: context.work.starting,
        project: project
      )
    )
    _draft = State(initialValue: initialDraft)
  }

  private var activePlace: WorkContext {
    gateway == context.gateway ? context : context.on(gateway) ?? context
  }

  var body: some View {
    let choices = model.choices

    NessaNewChatScreen(
      values: makeValues(choices: choices),
      draft: $draft,
      onBack: onBack,
      onPickProject: pickProject,
      onPickAgent: pickAgent,
      onPickComputer: pickComputer,
      onPickBranch: pickBranch,
      onStart: startChat
    )
    .onAppear(perform: applySavedDefaultsIfNeeded)
    .task(id: "\(gateway.rawValue):\(choices.project?.id ?? "")") {
      await model.readBranches()
    }
  }

  private func makeValues(choices: WorkStartForm) -> NewChatScreenValues {
    let computers = context.computers()
    let computerOptions = computers.map {
      NewChatOptionValue(id: $0.gatewayID.rawValue, label: $0.label)
    }
    let selectedComputerLabel = computers.first(where: { $0.gatewayID == gateway })?.label
      ?? activePlace.computerName
      ?? "Workstation"

    let projectOptions = model.store.channels.map {
      NewChatOptionValue(id: $0.id, label: $0.name)
    }
    let agentOptions = choices.agents.map {
      NewChatOptionValue(id: $0.id, label: $0.displayName)
    }
    let branchOptions = (choices.branches?.names ?? []).map {
      NewChatOptionValue(id: $0, label: $0)
    }

    let selectedBranchLabel: String
    switch model.branches {
    case .reading:
      selectedBranchLabel = "Loading…"
    case .failed:
      selectedBranchLabel = "Unavailable"
    case .none, .ready:
      selectedBranchLabel = choices.base?.branch ?? "Current branch"
    }

    return NewChatScreenValues(
      selectedProject: choices.project?.name ?? "No project",
      selectedAgent: choices.agent?.displayName ?? "Default",
      selectedComputer: selectedComputerLabel,
      selectedBranch: selectedBranchLabel,
      projects: projectOptions,
      agents: agentOptions,
      computers: computerOptions,
      branches: branchOptions,
      isStarting: model.store.busy,
      errorMessage: errorMessage
    )
  }

  private func applySavedDefaultsIfNeeded() {
    if !lastComputerID.isEmpty,
       let savedGateway = context.computers().first(where: { $0.gatewayID.rawValue == lastComputerID })?.gatewayID,
       savedGateway != gateway,
       let other = context.on(savedGateway)
    {
      gateway = savedGateway
      model.move(to: other.store, starting: other.work.starting)
    }

    if model.choices.project == nil, !lastProjectID.isEmpty,
       let savedProject = model.store.channels.first(where: { $0.id == lastProjectID })
    {
      model.move(to: savedProject)
    }

    if !lastAgentID.isEmpty,
       model.choices.agents.contains(where: { $0.id == lastAgentID })
    {
      model.pick(agent: lastAgentID, model: nil)
    }

    if !lastBranchName.isEmpty {
      model.pick(ownCopyOf: lastBranchName)
    }
  }

  private func pickProject(_ id: String?) {
    let channel = id.flatMap { id in model.store.channels.first { $0.id == id } }
    model.move(to: channel)
    lastProjectID = channel?.id ?? ""
  }

  private func pickAgent(_ id: String) {
    model.pick(agent: id, model: nil)
    lastAgentID = id
  }

  private func pickComputer(_ rawID: String) {
    guard let target = context.computers().first(where: { $0.gatewayID.rawValue == rawID })?.gatewayID,
          let other = context.on(target)
    else {
      return
    }
    gateway = target
    model.move(to: other.store, starting: other.work.starting)
    lastComputerID = rawID
  }

  private func pickBranch(_ branch: String?) {
    model.pick(ownCopyOf: branch)
    lastBranchName = branch ?? ""
  }

  private func startChat() {
    let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    let start = model.take()
    draft = ""
    errorMessage = nil
    onStart(gateway, start, trimmed)
  }
}
