import NessaDesignSystem
import SwiftUI

/// Changes how an open chat runs: its model, and what it may do before it asks. A choice shows
/// at once and goes back when the computer refuses it.
struct WorkRunChoices: View {
  let chat: String
  let run: ChatRun
  let agent: AgentProfile
  let starting: any WorkStarting
  @State private var model: String?
  @State private var freedom: AgentFreedom?
  /// A pick stays shown until the computer's next view of the chat, which then has it.
  @State private var changing = false
  @State private var problem: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      let current = model ?? run.nextModel
      AgentChoiceMenu(
        agents: [agent], agent: agent, model: agent.models.first { $0.id == current }
      ) { _, picked in
        if let picked, picked != current { change(to: picked) }
      }
      .disabled(changing || run.modelChange != nil)
      Rectangle().fill(WorkStartStyle.line).frame(height: 1)
      FreedomChoiceMenu(choices: run.freedoms, chosen: freedom ?? run.nextFreedom) { picked in
        if picked != freedom ?? run.nextFreedom { change(to: picked) }
      }
      .disabled(changing || run.freedomChange != nil)
      if let problem {
        Text(problem).font(MessagesStyle.caption).foregroundStyle(MessagesStyle.danger)
          .padding(.horizontal, NessaSpacing.xs)
          .padding(.top, NessaSpacing.xs)
          .transition(.opacity)
      }
    }
    .animation(NessaMotion.standard(), value: problem)
    .onChange(of: run) {
      guard !changing else { return }
      model = nil
      freedom = nil
    }
  }

  private func change(to picked: String) {
    model = picked
    change { try await starting.setModel(picked, agent: run.agent, in: chat) }
  }

  private func change(to picked: AgentFreedom) {
    freedom = picked
    change { try await starting.setFreedom(picked, in: chat) }
  }

  private func change(_ make: @escaping @MainActor () async throws -> Void) {
    changing = true
    problem = nil
    Task {
      do { try await make() } catch {
        problem = Self.reason(error)
        model = nil
        freedom = nil
      }
      changing = false
    }
  }

  private static func reason(_ error: any Error) -> String {
    switch error as? WorkRefusal {
    case WorkRefusal(code: "turn_running"): "It’s working. Change this once it’s done."
    case WorkRefusal(code: "selection_changed"): "This was changed somewhere else just now."
    case WorkRefusal(code: "model_change_not_applied"): "The agent didn’t take this model."
    default: WorkCopy.reason(error)
    }
  }
}
