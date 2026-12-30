import NessaDesignSystem
import SwiftUI

/// Projects tab screen: lists all projects with expandable working agent stacks,
/// followed by chats that belong to no project.
///
/// Pure drawing view: takes only ``ProjectsValues`` and ``ProjectsActions``.
struct ProjectsScreen: View {
  @Environment(\.nessaMetrics) private var metrics
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  let values: ProjectsValues
  let actions: ProjectsActions

  @State private var expandedProjects: Set<GatewayItemID> = []

  var body: some View {
    NessaScreenFrame("Projects", isTabTitle: true) {
      NessaIconButton(
        .search,
        variant: .filled,
        accessibilityLabel: "Search chats",
        action: actions.openSearch
      )
    } content: {
      if values.isEmpty {
        NessaEmptyPlace(
          icon: .folder,
          title: "No projects yet",
          subtitle: "Projects from your connected computers will appear here."
        )
      } else {
        ScrollView {
          VStack(alignment: .leading, spacing: metrics.groupGap) {
            ForEach(values.groups) { group in
              if !group.projects.isEmpty {
                VStack(alignment: .leading, spacing: NessaSpacing.xs) {
                  if let title = group.title {
                    NessaGroupTitle(title, count: group.projects.count)
                  }

                  VStack(spacing: NessaSpacing.rowGap) {
                    ForEach(group.projects) { project in
                      projectRowBlock(project)
                    }
                  }
                }
              }
            }

            if !values.unassignedChats.isEmpty {
              NessaFoldingGroup(
                title: "Not in a project",
                items: values.unassignedChats,
                initialLimit: ProjectsValues.unassignedInitialLimit,
                isFoldable: true,
                showAllLabel: { count in "Show all \(count)" }
              ) { chat in
                Button {
                  actions.openChat(chat.id)
                } label: {
                  NessaListRow(
                    title: chat.title,
                    detail: chat.detail,
                    isSelected: chat.isSelected
                  ) {
                    NessaAgentAvatar(
                      agent: chat.agent,
                      progress: chat.state.progressMode,
                      badge: chat.state.badge
                    )
                  } trailing: {
                    NessaCountLabel(chat.age)
                  }
                }
                .buttonStyle(.nessaPress)
              }
            }
          }
          .padding(.horizontal, metrics.pageMargin)
          .padding(.top, NessaSpacing.xs)
          .padding(.bottom, NessaSpacing.xl)
        }
        .refreshable {
          await actions.refresh()
        }
      }
    }
  }

  private func projectRowBlock(_ project: ProjectRowValue) -> some View {
    let isExpanded = expandedProjects.contains(project.id)

    return VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
      HStack(spacing: NessaSpacing.xs) {
        Button {
          actions.openProject(project.id)
        } label: {
          NessaListRow(
            title: project.name,
            detail: project.detail,
            isSelected: project.isSelected
          ) {
            NessaIcon(.folder, size: 20)
              .foregroundStyle(NessaColor.ink)
              .frame(width: metrics.avatarSize, height: metrics.avatarSize)
              .background(NessaColor.control, in: Circle())
          } trailing: {
            if project.workingAgents.isEmpty, let age = project.age {
              NessaCountLabel(age)
            }
          }
        }
        .buttonStyle(.nessaPress)

        if !project.workingAgents.isEmpty {
          NessaAvatarStack(
            items: project.avatarStackItems,
            maxVisible: ProjectRowValue.maxStackedAvatars,
            accessibilityLabel: "\(project.workingAgents.count) working agents in \(project.name)"
          ) {
            toggleExpanded(project.id)
          }
        }
      }

      if isExpanded && !project.workingAgents.isEmpty {
        VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
          ForEach(project.previewAgents) { agentRow in
            Button {
              actions.openChat(agentRow.id)
            } label: {
              NessaListRow(
                title: agentRow.title,
                detail: agentRow.detail,
                isSelected: agentRow.isSelected
              ) {
                NessaAgentAvatar(
                  agent: agentRow.agent,
                  size: metrics.stackedAvatarSize,
                  progress: agentRow.state.progressMode,
                  badge: agentRow.state.badge
                )
              } trailing: {
                NessaCountLabel(agentRow.age)
              }
            }
            .buttonStyle(.nessaPress)
          }

          if project.showsAllLink {
            Button {
              actions.openProjectChats(project.id)
            } label: {
              Text(project.showAllLabel)
                .nessaFont(.secondLine)
                .foregroundStyle(NessaColor.quietInk)
                .frame(maxWidth: .infinity, minHeight: metrics.minTapTarget, alignment: .leading)
                .padding(.horizontal, NessaSpacing.sm)
                .contentShape(Rectangle())
            }
            .buttonStyle(.nessaPress)
          }
        }
        .padding(.leading, NessaSpacing.lg)
        .transition(.opacity.combined(with: .move(edge: .top)))
      }
    }
  }

  private func toggleExpanded(_ id: GatewayItemID) {
    withAnimation(reduceMotion ? nil : NessaMotion.standard()) {
      if expandedProjects.contains(id) {
        expandedProjects.remove(id)
      } else {
        expandedProjects.insert(id)
      }
    }
  }
}

// MARK: - Previews

#if DEBUG
private enum ProjectsPreviewFixtures {
  static let gateway = GatewayID.standIn("preview")

  static func workingAgents(count: Int, prefix: String) -> [TodayChatRowValue] {
    let agents = ["claude", "codex", "gemini", nil]
    return (0..<count).map { index in
      TodayChatRowValue(
        id: GatewayItemID(gateway: gateway, raw: "\(prefix)-\(index)"),
        title: "Worker \(index + 1)",
        detail: "Building SwiftUI screen",
        age: "\(index + 1)m",
        agent: agents[index % agents.count],
        state: .working(done: index % 3, total: 4)
      )
    }
  }

  static func values(agentCount: Int) -> ProjectsValues {
    let project = ProjectRowValue(
      id: GatewayItemID(gateway: gateway, raw: "proj-ios"),
      name: "nessa-ios",
      detail: agentCount > 0 ? "\(agentCount) working" : "Quiet",
      age: "2m",
      workingAgents: workingAgents(count: agentCount, prefix: "ios")
    )
    let quietProject = ProjectRowValue(
      id: GatewayItemID(gateway: gateway, raw: "proj-agent"),
      name: "nessa-agent",
      detail: "Coordinator ready",
      age: "1h"
    )
    let unassigned = TodayChatRowValue(
      id: GatewayItemID(gateway: gateway, raw: "loose-1"),
      title: "Quick architecture note",
      detail: "Not tied to a folder",
      age: "14m",
      agent: "claude",
      state: .quiet
    )
    return ProjectsValues(
      groups: [ProjectsGroupValue(id: "all", projects: [project, quietProject])],
      unassignedChats: [unassigned]
    )
  }
}

#Preview("Projects — 0 Agents (Dark)") {
  ProjectsScreen(values: ProjectsPreviewFixtures.values(agentCount: 0), actions: ProjectsActions())
    .preferredColorScheme(.dark)
}

#Preview("Projects — 1 Agent (Light)") {
  ProjectsScreen(values: ProjectsPreviewFixtures.values(agentCount: 1), actions: ProjectsActions())
    .preferredColorScheme(.light)
}

#Preview("Projects — 20 Agents (Dark)") {
  ProjectsScreen(values: ProjectsPreviewFixtures.values(agentCount: 20), actions: ProjectsActions())
    .preferredColorScheme(.dark)
}

#Preview("Projects — 20 Agents (Light)") {
  ProjectsScreen(values: ProjectsPreviewFixtures.values(agentCount: 20), actions: ProjectsActions())
    .preferredColorScheme(.light)
}
#endif
