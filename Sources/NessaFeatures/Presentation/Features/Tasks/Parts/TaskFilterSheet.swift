import NessaDesignSystem
import SwiftUI

/// Filter sheet for the Tasks tab: filter by project, agent, and priority using
/// `NessaSheetFrame`, `NessaSegments`, and `NessaPropertyList`.
struct TaskFilterSheet: View {
  @Environment(\.nessaMetrics) private var metrics

  @Binding var filter: TaskFilterState
  let options: TaskFilterOptions
  let onClose: () -> Void

  private enum PriorityChoice: Hashable {
    case all
    case specific(NessaTaskPriority)

    var title: String {
      switch self {
      case .all: "All"
      case .specific(let priority): priority.displayTitle
      }
    }
  }

  var body: some View {
    NessaSheetFrame(
      title: "Filter tasks",
      subtitle: filter.activeFilterCount > 0 ? "\(filter.activeFilterCount) active" : nil,
      onClose: onClose
    ) {
      ScrollView {
        VStack(alignment: .leading, spacing: metrics.groupGap) {
          prioritySection
          if !options.projects.isEmpty {
            projectSection
          }
          if !options.agents.isEmpty {
            agentSection
          }

          HStack(spacing: NessaSpacing.sm) {
            NessaMainButton("Clear", variant: .quiet) {
              filter.clearFilters()
            }
            NessaMainButton("Done", variant: .primary, action: onClose)
          }
          .padding(.top, NessaSpacing.xs)
        }
        .padding(metrics.pageMargin)
      }
    }
  }

  private var priorityChoices: [PriorityChoice] {
    [.all] + NessaTaskPriority.menuOrder.filter { $0 != .none }.map { .specific($0) }
  }

  private var priorityBinding: Binding<PriorityChoice> {
    Binding(
      get: {
        if let priority = filter.priority { return .specific(priority) }
        return .all
      },
      set: { next in
        switch next {
        case .all: filter.priority = nil
        case .specific(let priority): filter.priority = priority
        }
      }
    )
  }

  private var prioritySection: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.xs) {
      NessaGroupTitle("Priority")
      ScrollView(.horizontal, showsIndicators: false) {
        NessaSegments(
          options: priorityChoices,
          selection: priorityBinding,
          title: \.title
        )
      }
    }
  }

  private var projectSection: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.xs) {
      NessaGroupTitle("Project")
      NessaPropertyList {
        NessaPropertyRow(
          label: "All projects",
          value: filter.projectID == nil ? "Selected" : ""
        ) {
          filter.projectID = nil
        }

        ForEach(options.projects) { project in
          Rectangle()
            .fill(NessaColor.hairline)
            .frame(height: 1)
            .padding(.leading, NessaSpacing.md)

          NessaPropertyRow(
            label: project.title,
            value: filter.projectID == project.id ? "Selected" : ""
          ) {
            filter.projectID = project.id
          }
        }
      }
    }
  }

  private var agentSection: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.xs) {
      NessaGroupTitle("Agent")
      NessaPropertyList {
        NessaPropertyRow(
          label: "All agents",
          value: filter.agentName == nil ? "Selected" : ""
        ) {
          filter.agentName = nil
        }

        ForEach(options.agents, id: \.self) { agent in
          Rectangle()
            .fill(NessaColor.hairline)
            .frame(height: 1)
            .padding(.leading, NessaSpacing.md)

          NessaPropertyRow(
            label: agent,
            value: filter.agentName == agent ? "Selected" : ""
          ) {
            filter.agentName = agent
          }
        }
      }
    }
  }
}

// MARK: - Previews

private struct TaskFilterSheetPreview: View {
  @State private var filter = TaskFilterState(priority: .high)

  var body: some View {
    let gw = GatewayID(rawValue: "gw-1")!
    TaskFilterSheet(
      filter: $filter,
      options: TaskFilterOptions(
        projects: [
          TaskFilterChoice(id: GatewayItemID(gateway: gw, raw: "ios"), title: "nessa-ios"),
          TaskFilterChoice(id: GatewayItemID(gateway: gw, raw: "agent"), title: "nessa-agent"),
        ],
        agents: ["Claude", "Codex", "Gemini"],
        priorities: [.urgent, .high, .medium, .low]
      ),
      onClose: {}
    )
    .padding(NessaSpacing.md)
    .background(NessaColor.ground)
  }
}

#Preview("TaskFilterSheet — Dark") {
  TaskFilterSheetPreview()
    .preferredColorScheme(.dark)
}

#Preview("TaskFilterSheet — Light") {
  TaskFilterSheetPreview()
    .preferredColorScheme(.light)
}
