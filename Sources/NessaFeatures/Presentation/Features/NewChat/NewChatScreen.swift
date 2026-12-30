import NessaDesignSystem
import SwiftUI

/// Pure presentational screen for configuring and starting a new chat.
///
/// Named `NessaNewChatScreen` while legacy `Work/Start/NewChatScreen` remains in the
/// module until Step 10 cleanup.
public struct NessaNewChatScreen: View {
  @Environment(\.nessaMetrics) private var metrics
  @Environment(\.nessaScreenPlacement) private var placement

  private let values: NewChatScreenValues
  @Binding private var draft: String
  private let onBack: (() -> Void)?
  private let onPickProject: (String?) -> Void
  private let onPickAgent: (String) -> Void
  private let onPickComputer: (String) -> Void
  private let onPickBranch: (String?) -> Void
  private let onStart: () -> Void

  public init(
    values: NewChatScreenValues,
    draft: Binding<String>,
    onBack: (() -> Void)? = nil,
    onPickProject: @escaping (String?) -> Void = { _ in },
    onPickAgent: @escaping (String) -> Void = { _ in },
    onPickComputer: @escaping (String) -> Void = { _ in },
    onPickBranch: @escaping (String?) -> Void = { _ in },
    onStart: @escaping () -> Void = {}
  ) {
    self.values = values
    self._draft = draft
    self.onBack = onBack
    self.onPickProject = onPickProject
    self.onPickAgent = onPickAgent
    self.onPickComputer = onPickComputer
    self.onPickBranch = onPickBranch
    self.onStart = onStart
  }

  public var body: some View {
    NessaScreenFrame("New chat", back: onBack) {
      ScrollView {
        VStack(alignment: .leading, spacing: NessaSpacing.md) {
          NessaGroupTitle("Where it runs")

          NessaPropertyList {
            projectRow
            divider
            agentRow
            divider
            computerRow
            divider
            branchRow
          }

          if let errorMessage = values.errorMessage, !errorMessage.isEmpty {
            Text(errorMessage)
              .nessaFont(.secondLine)
              .foregroundStyle(NessaColor.removed)
          }
        }
        .padding(.horizontal, horizontalMargin)
        .padding(.vertical, NessaSpacing.md)
      }
    } foot: {
      NessaMessageBox(
        placeholder: "What should the agent work on?",
        text: $draft,
        mode: .multiLine,
        isSending: values.isStarting,
        onSend: onStart
      )
      .padding(.horizontal, horizontalMargin)
      .padding(.vertical, NessaSpacing.xs)
    }
  }

  private var horizontalMargin: CGFloat {
    placement == .detail ? metrics.detailMargin : metrics.pageMargin
  }

  private var divider: some View {
    Rectangle()
      .fill(NessaColor.hairline)
      .frame(height: 1)
      .padding(.leading, NessaSpacing.md)
  }

  @ViewBuilder
  private var projectRow: some View {
    if values.projects.isEmpty {
      NessaPropertyRow(label: "Project", value: values.selectedProject)
    } else {
      Menu {
        ForEach(values.projects) { project in
          Button(project.label) {
            onPickProject(project.id)
          }
        }
        Divider()
        Button("No project") {
          onPickProject(nil)
        }
      } label: {
        NessaPropertyRow(label: "Project", value: values.selectedProject, showsChevron: true)
      }
      .buttonStyle(.plain)
    }
  }

  @ViewBuilder
  private var agentRow: some View {
    if values.agents.isEmpty {
      NessaPropertyRow(label: "Agent", value: values.selectedAgent)
    } else {
      Menu {
        ForEach(values.agents) { agent in
          Button(agent.label) {
            onPickAgent(agent.id)
          }
        }
      } label: {
        NessaPropertyRow(label: "Agent", value: values.selectedAgent, showsChevron: true)
      }
      .buttonStyle(.plain)
    }
  }

  @ViewBuilder
  private var computerRow: some View {
    if values.computers.count <= 1 {
      NessaPropertyRow(label: "Computer", value: values.selectedComputer)
    } else {
      Menu {
        ForEach(values.computers) { computer in
          Button(computer.label) {
            onPickComputer(computer.id)
          }
        }
      } label: {
        NessaPropertyRow(label: "Computer", value: values.selectedComputer, showsChevron: true)
      }
      .buttonStyle(.plain)
    }
  }

  @ViewBuilder
  private var branchRow: some View {
    if values.branches.isEmpty {
      NessaPropertyRow(label: "Starting branch", value: values.selectedBranch)
    } else {
      Menu {
        Button("Current branch") {
          onPickBranch(nil)
        }
        Divider()
        ForEach(values.branches) { branch in
          Button(branch.label) {
            onPickBranch(branch.id)
          }
        }
      } label: {
        NessaPropertyRow(label: "Starting branch", value: values.selectedBranch, showsChevron: true)
      }
      .buttonStyle(.plain)
    }
  }
}

// MARK: - Previews

private struct NessaNewChatScreenPreview: View {
  @State private var draft = ""
  @State private var project = "nessa-ios"
  @State private var agent = "Claude"
  @State private var computer = "MacBook Pro"
  @State private var branch = "ios-v2-ui"

  var body: some View {
    NessaNewChatScreen(
      values: NewChatScreenValues(
        selectedProject: project,
        selectedAgent: agent,
        selectedComputer: computer,
        selectedBranch: branch,
        projects: [
          .init(id: "nessa-ios", label: "nessa-ios"),
          .init(id: "nessa-agent", label: "nessa-agent"),
        ],
        agents: [
          .init(id: "claude", label: "Claude"),
          .init(id: "codex", label: "Codex"),
          .init(id: "antigravity", label: "Antigravity"),
        ],
        computers: [
          .init(id: "mbp", label: "MacBook Pro"),
          .init(id: "studio", label: "Mac Studio"),
        ],
        branches: [
          .init(id: "main", label: "main"),
          .init(id: "ios-v2-ui", label: "ios-v2-ui"),
        ]
      ),
      draft: $draft,
      onBack: {},
      onPickProject: { project = $0 ?? "No project" },
      onPickAgent: { agent = $0.capitalized },
      onPickComputer: { computer = $0 },
      onPickBranch: { branch = $0 ?? "Current branch" },
      onStart: {}
    )
  }
}

#Preview("NewChat — Dark") {
  NessaNewChatScreenPreview()
    .preferredColorScheme(.dark)
}

#Preview("NewChat — Light") {
  NessaNewChatScreenPreview()
    .preferredColorScheme(.light)
}
