import NessaDesignSystem
import SwiftUI

/// Actions emitted by ``TasksScreen`` to its coordinator.
struct TasksActions {
  let openTask: (GatewayItemID) -> Void
  let refresh: () async -> Void
  let clearFilters: () -> Void
  let openNewTask: () -> Void
  let loadMore: (NessaTaskStatus) -> Void
}

/// Pure drawing screen for the top-level Tasks tab: shows all tasks across projects grouped
/// by status in foldable sections, with search, filter indicator, and incremental loading.
struct TasksScreen: View {
  @Environment(\.nessaMetrics) private var metrics

  let groups: [TaskStatusGroupValue]
  @Binding var searchQuery: String
  /// What the list can be narrowed by, with what is chosen.
  let filters: [NessaFilterSection]
  let isLoading: Bool
  let canCreateTask: Bool
  let actions: TasksActions

  @State private var showingSearch = false

  var body: some View {
    NessaScreenFrame(
      "Tasks",
      isTabTitle: true
    ) {
      HStack(spacing: NessaSpacing.xs) {
        NessaIconButton(
          .search,
          variant: showingSearch ? .selected : .filled,
          accessibilityLabel: showingSearch ? "Hide search" : "Search tasks"
        ) {
          showingSearch.toggle()
          if !showingSearch { searchQuery = "" }
        }

        NessaFilterMenu("Filter tasks", sections: filters)

        if canCreateTask {
          NessaIconButton(
            .plus,
            variant: .filled,
            accessibilityLabel: "New task",
            action: actions.openNewTask
          )
        }
      }
    } content: {
      ScrollView {
        LazyVStack(alignment: .leading, spacing: metrics.groupGap) {
          if showingSearch {
            NessaField(
              "Search tasks",
              text: $searchQuery,
              leadingIcon: .search,
              clearAccessibilityLabel: "Clear task search"
            )
          }

          if groups.isEmpty {
            emptyState
          } else {
            ForEach(groups) { group in
              VStack(alignment: .leading, spacing: NessaSpacing.xs) {
                NessaFoldingGroup(
                  title: group.title,
                  items: group.tasks
                ) { task in
                  taskCardButton(task)
                }

                if group.hasMore {
                  Button { actions.loadMore(group.status) } label: {
                    Text("Show more")
                      .nessaFont(.secondLine)
                      .foregroundStyle(NessaColor.quietInk)
                      .frame(
                        maxWidth: .infinity, minHeight: metrics.minTapTarget, alignment: .leading)
                      .contentShape(Rectangle())
                  }
                  .buttonStyle(.nessaPress)
                }
              }
            }
          }
        }
        .padding(.horizontal, metrics.pageMargin)
        .padding(.top, NessaSpacing.xs)
        .padding(.bottom, NessaSpacing.xl)
      }
      .scrollDismissesKeyboard(.interactively)
      .refreshable { await actions.refresh() }
    }
  }

  private var filtered: Bool { filters.contains { $0.selection.wrappedValue != nil } }

  @ViewBuilder
  private var emptyState: some View {
    if isLoading {
      ProgressView()
        .frame(maxWidth: .infinity, minHeight: 200)
    } else if filtered || !searchQuery.isEmpty {
      NessaEmptyPlace(
        icon: .tasks,
        title: "No matching tasks",
        subtitle: "Try adjusting your search or active filters.",
        actionTitle: "Clear filters",
        action: actions.clearFilters
      )
    } else {
      NessaEmptyPlace(
        icon: .tasks,
        title: "No tasks yet",
        subtitle: "Tasks across your connected projects will appear here.",
        actionTitle: canCreateTask ? "New task" : nil,
        action: canCreateTask ? actions.openNewTask : nil
      )
    }
  }

  private func taskCardButton(_ task: TaskCardValue) -> some View {
    Button {
      actions.openTask(task.id)
    } label: {
      NessaCard {
        HStack(alignment: .top, spacing: NessaSpacing.sm) {
          taskAvatar(for: task)

          VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
            Text(task.title)
              .nessaFont(.textSemibold)
              .foregroundStyle(NessaColor.ink)
              .multilineTextAlignment(.leading)

            if let doing = task.doing, !doing.isEmpty {
              Text(doing)
                .nessaFont(.secondLine)
                .foregroundStyle(NessaColor.quietInk)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            }

            Text(task.metadataSummary)
              .nessaFont(.age)
              .foregroundStyle(NessaColor.quietInk)
              .lineLimit(1)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
      .overlay {
        if task.isSelected {
          RoundedRectangle(cornerRadius: metrics.cardRadius, style: .continuous)
            .fill(NessaColor.selected.opacity(0.45))
            .allowsHitTesting(false)
        }
      }
    }
    .buttonStyle(.nessaPress)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(task.isSelected ? .isSelected : [])
  }

  @ViewBuilder
  private func taskAvatar(for task: TaskCardValue) -> some View {
    if task.agentName == nil && task.progress == nil {
      // Empty neutral circle when nobody has started the task yet.
      Circle()
        .strokeBorder(NessaColor.hairline, lineWidth: 1.5)
        .frame(width: metrics.avatarSize, height: metrics.avatarSize)
        .accessibilityHidden(true)
    } else {
      NessaAgentAvatar(
        agent: task.agentName,
        progress: task.progress,
        badge: task.status == .done ? .done : nil
      )
    }
  }
}

// MARK: - Previews

private struct TasksScreenPreview: View {
  @State private var query = ""

  private var sampleGroups: [TaskStatusGroupValue] {
    let gw = GatewayID(rawValue: "gw-1")!
    let ios = GatewayItemID(gateway: gw, raw: "ios")
    let agent = GatewayItemID(gateway: gw, raw: "agent")
    let working = TaskCardValue(
      id: GatewayItemID(gateway: gw, raw: "t-1"),
      number: 42,
      title: "Rebuild Tasks and Artifacts tabs with v2 design system",
      doing: "Running verification checks on TasksScreen",
      status: .working,
      priority: .high,
      projectID: ios,
      projectName: "nessa-ios",
      agentName: "Claude",
      progress: .steps(done: 3, total: 5),
      updatedAtMs: 1_700_000_200_000,
      isSelected: true
    )
    let todo = TaskCardValue(
      id: GatewayItemID(gateway: gw, raw: "t-2"),
      number: 43,
      title: "Add cross-project artifact pagination cursor",
      doing: nil,
      status: .todo,
      priority: .medium,
      projectID: agent,
      projectName: "nessa-agent",
      agentName: nil,
      progress: nil,
      updatedAtMs: 1_700_000_100_000,
      isSelected: false
    )
    return TasksFeedBuilder.groupByStatus([working, todo])
  }

  var body: some View {
    TasksScreen(
      groups: sampleGroups,
      searchQuery: $query,
      filters: [],
      isLoading: false,
      canCreateTask: true,
      actions: TasksActions(
        openTask: { _ in },
        refresh: {},
        clearFilters: {},
        openNewTask: {},
        loadMore: { _ in }
      )
    )
  }
}

#Preview("TasksScreen — Dark") {
  TasksScreenPreview()
    .preferredColorScheme(.dark)
}

#Preview("TasksScreen — Light") {
  TasksScreenPreview()
    .preferredColorScheme(.light)
}
