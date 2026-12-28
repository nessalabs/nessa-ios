import NessaDesignSystem
import SwiftUI

/// Which agent works, and on which of its models.
struct AgentChoiceMenu: View {
  let agents: [AgentProfile]
  let agent: AgentProfile
  let model: AgentModel?
  let onPick: (_ agent: String, _ model: String?) -> Void

  var body: some View {
    let opens = agents.count > 1 || offered(by: agent).count > 1
    let row = WorkChoiceRow("Agent", value: agent.label(with: model), icon: .layers, opens: opens)
    if opens {
      Menu {
        if agents.count == 1 {
          models(of: agent)
        } else {
          ForEach(agents) { option in
            if offered(by: option).count > 1 {
              Menu {
                models(of: option)
              } label: {
                MenuChoice(option.displayName, chosen: option.id == agent.id)
              }
            } else {
              Button { onPick(option.id, offered(by: option).first?.id) } label: {
                MenuChoice(option.displayName, chosen: option.id == agent.id)
              }
            }
          }
        }
      } label: {
        row
      }
      .workChoiceMenu()
    } else {
      row
    }
  }

  private func offered(by option: AgentProfile) -> [AgentModel] {
    option.offered(using: option.id == agent.id ? model?.id : nil)
  }

  private func models(of option: AgentProfile) -> some View {
    ForEach(offered(by: option)) { choice in
      Button { onPick(option.id, choice.id) } label: {
        MenuChoice(choice.displayName, chosen: option.id == agent.id && choice.id == model?.id)
      }
    }
  }
}

/// What the agent may do before it asks.
struct FreedomChoiceMenu: View {
  let choices: [FreedomChoice]
  let chosen: AgentFreedom
  let onPick: (AgentFreedom) -> Void

  var body: some View {
    let opens = choices.count > 1
    let row = WorkChoiceRow("May do", value: chosen.title, icon: .decisions, opens: opens)
    if opens {
      Menu {
        ForEach(choices) { choice in
          Button { onPick(choice.id) } label: {
            MenuChoice(choice.id.title, chosen: choice.id == chosen)
            Text(choice.detail)
          }
        }
      } label: {
        row
      }
      .workChoiceMenu()
    } else {
      row
    }
  }
}

/// The branch a chat starts from: the project's folder as it is, or a copy of its own.
struct BranchChoiceMenu: View {
  let branches: WorkBranches
  let base: WorkBase?
  let onPick: (_ ownCopyOf: String?) -> Void
  /// Shows every branch, once there are more than a menu holds well.
  let onSearch: () -> Void
  private static let listed = 12

  var body: some View {
    Menu {
      Button { onPick(nil) } label: {
        MenuChoice(branches.current ?? "As it is now", chosen: base == nil)
        Text("In the project’s folder")
      }
      Section("In its own copy, from") {
        ForEach(branches.names.prefix(Self.listed), id: \.self) { name in
          Button { onPick(name) } label: { MenuChoice(name, chosen: base?.branch == name) }
        }
        if branches.names.count > Self.listed {
          Button("Another branch…", action: onSearch)
        }
      }
    } label: {
      WorkChoiceRow("Starts from", value: value, icon: .branch)
    }
    .workChoiceMenu()
  }

  private var value: String {
    if let base { return "\(base.branch), own copy" }
    return branches.current ?? "The project’s folder"
  }
}

/// All branches of a project, to find one by name.
struct BranchPicker: View {
  let branches: WorkBranches
  let chosen: String?
  let onPick: (String) -> Void
  @State private var words = ""
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    let names = branches.found(by: words)
    NavigationStack {
      Group {
        if names.isEmpty {
          WorkNotice("No branch has this name.")
        } else {
          ScrollView {
            LazyVStack(spacing: 0) {
              ForEach(names, id: \.self) { name in
                Button {
                  onPick(name)
                  dismiss()
                } label: {
                  WorkRow(name, chosen: name == chosen) {
                    NessaIcon(.branch, size: WorkStyle.rowIcon)
                  }
                }
                .buttonStyle(.nessaPress)
              }
              if branches.cut {
                Text("Not every branch is listed. Type the whole name of one that’s missing.")
                  .font(WorkStyle.group)
                  .foregroundStyle(WorkStyle.faintInk)
                  .padding(WorkStyle.rowInset)
              }
            }
            .padding(.horizontal, NessaSpacing.xs)
          }
          .messagesScrollEdges()
        }
      }
      .background(NessaColor.background)
      .searchable(text: $words, prompt: "Branches")
      .autocorrectionDisabled()
      .navigationTitle("Its own copy, from")
      .nessaInlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
      }
    }
    .presentationDetents([.medium, .large])
  }
}

extension AgentFreedom {
  var title: String {
    switch self {
    case .ask: "Ask before changes"
    case .auto: "Ask when unsure"
    case .full: "Never ask"
    }
  }
}

extension View {
  /// A row that opens its choices keeps its own look, and them in the order written.
  func workChoiceMenu() -> some View {
    menuIndicator(.hidden).menuOrder(.fixed).buttonStyle(.nessaPress)
  }
}
