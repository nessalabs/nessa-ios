import Foundation

/// One new chat being put together: the computer it runs on and the choices it starts with.
@Observable @MainActor final class NewChatModel {
  /// What is known of the project's branches.
  enum Branches: Equatable {
    /// No project, no repository, or a computer that can't say: nothing to choose.
    case none
    case reading
    case ready
    case failed
  }

  private(set) var store: MessagesViewModel
  private(set) var branches = Branches.none
  private var form: WorkStartForm
  @ObservationIgnored private var starting: (any WorkStarting)?

  init(store: MessagesViewModel, starting: (any WorkStarting)?, project: String?) {
    self.store = store
    self.starting = starting
    let project = store.channels.first { $0.channelId == project }
    form = WorkStartForm(project: project, habit: store.startHabits.habit(in: project?.id))
    branches = pending
  }

  /// The choices as they stand, over the agents the computer offers now.
  var choices: WorkStartForm {
    var form = form
    form.agents = store.agentProfiles
    return form
  }

  /// Everything the start depends on is known, so what is shown is what is asked for.
  var settled: Bool { branches == .none || branches == .ready || !form.habit.ownCopy }

  func move(to project: NessaChannel?) {
    guard project?.id != form.project?.id else { return }
    form.move(to: project, habit: store.startHabits.habit(in: project?.id))
    branches = pending
  }

  /// Another computer has projects of its own; one of the same name is taken for the same work.
  func move(to store: MessagesViewModel, starting: (any WorkStarting)?) {
    guard store !== self.store else { return }
    let name = form.project?.name
    self.store = store
    self.starting = starting
    let project = name.flatMap { name in store.channels.first { $0.name == name } }
    form.move(to: project, habit: store.startHabits.habit(in: project?.id))
    branches = pending
  }

  func pick(agent: String, model: String?) { form.pick(agent: agent, model: model) }
  func pick(_ freedom: AgentFreedom) { form.pick(freedom) }
  func pick(ownCopyOf branch: String?) { form.pick(ownCopyOf: branch) }

  /// Reads the branches of the project chosen now; an answer for one left since is dropped.
  func readBranches() async {
    guard let starting, let project = form.project?.id, branches != .ready else { return }
    branches = .reading
    let owner = store
    let outcome: (Branches, WorkBranches?)
    do {
      let read = try await starting.branches(of: project)
      outcome = read.names.isEmpty ? (.none, nil) : (.ready, read)
    } catch let refusal as WorkRefusal where Self.branchless.contains(refusal) {
      outcome = (.none, nil)
    } catch {
      outcome = (.failed, nil)
    }
    guard owner === store, project == form.project?.id, !Task.isCancelled else { return }
    (branches, form.branches) = outcome
  }

  /// What to start, kept as this project's habit.
  func take() -> WorkStart {
    store.startHabits.keep(form.habit, in: form.project?.id)
    return choices.start
  }

  private static let branchless: [WorkRefusal] = [
    .notOffered, WorkRefusal(code: "not_a_repository"),
  ]
  private var pending: Branches { starting == nil || form.project == nil ? .none : .reading }
}
