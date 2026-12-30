import NessaDesignSystem
import SwiftUI

/// Project screen showing the project's Coordinator chat and grouped Chats
/// (Needs you, Working, Earlier) plus tabs (phone) or side icons (Duo).
///
/// Pure drawing view: takes only ``ProjectValues``, ``ProjectActions``, and optional
/// content slots for the coordinator chat and non-chat places.
struct ProjectScreen<CoordinatorContent: View, PlaceContent: View>: View {
  @Environment(\.nessaMetrics) private var metrics
  @Environment(\.nessaScreenPlacement) private var placement

  let values: ProjectValues
  let actions: ProjectActions
  private let coordinatorContent: () -> CoordinatorContent
  private let placeContent: (ProjectPlaceTab) -> PlaceContent

  init(
    values: ProjectValues,
    actions: ProjectActions,
    @ViewBuilder coordinatorContent: @escaping () -> CoordinatorContent,
    @ViewBuilder placeContent: @escaping (ProjectPlaceTab) -> PlaceContent
  ) {
    self.values = values
    self.actions = actions
    self.coordinatorContent = coordinatorContent
    self.placeContent = placeContent
  }

  var body: some View {
    let tabBinding = Binding<ProjectPlaceTab>(
      get: { resolvedTab },
      set: { actions.selectTab($0) }
    )

    NessaScreenFrame(
      values.name,
      detail: values.folder.isEmpty ? nil : values.folder,
      back: actions.back
    ) {
      if placement == .alone {
        VStack(spacing: 0) {
          NessaProjectTabs(
            items: ProjectPlaceTab.phoneTabs(hasRepository: values.hasRepository).map { tab in
              NessaProjectTabs<ProjectPlaceTab>.Item(
                id: tab,
                title: tab.title,
                icon: tab.icon
              )
            },
            selection: tabBinding
          )
          .padding(.horizontal, metrics.pageMargin)
          .padding(.bottom, NessaSpacing.xs)

          activeBody
        }
      } else {
        HStack(spacing: 0) {
          activeBody
            .frame(maxWidth: .infinity, maxHeight: .infinity)

          Rectangle()
            .fill(NessaColor.hairline)
            .frame(width: 1)
            .accessibilityHidden(true)

          NessaSideIcons(
            items: ProjectPlaceTab.duoSideTabs(hasRepository: values.hasRepository).map { tab in
              NessaSideIconItem(id: tab, title: tab.title, icon: tab.icon)
            },
            selection: tabBinding
          ) {
            NessaIconButton(
              .details,
              variant: .quiet,
              accessibilityLabel: "Chat details",
              action: actions.openDetails
            )
            NessaIconButton(
              .split,
              variant: .quiet,
              accessibilityLabel: "Expand",
              action: actions.toggleExpand
            )
          }
        }
      }
    }
  }

  private var resolvedTab: ProjectPlaceTab {
    if placement != .alone && values.selectedTab == .coordinator {
      return .chats
    }
    if values.selectedTab == .github && !values.hasRepository {
      return placement == .alone ? .coordinator : .chats
    }
    return values.selectedTab
  }

  @ViewBuilder
  private var activeBody: some View {
    switch resolvedTab {
    case .coordinator:
      if CoordinatorContent.self != EmptyView.self {
        coordinatorContent()
      } else {
        NessaEmptyPlace(
          icon: .agents,
          title: "Coordinator",
          subtitle: "Coordinate work across \(values.name).",
          actionTitle: "Open coordinator",
          action: actions.openCoordinator
        )
      }

    case .chats:
      chatsList

    case .files, .github, .terminal, .browser, .handoffs:
      if PlaceContent.self != EmptyView.self {
        placeContent(resolvedTab)
      } else {
        NessaEmptyPlace(
          icon: resolvedTab.icon,
          title: resolvedTab.emptyPlaceTitle
        )
      }
    }
  }

  @ViewBuilder
  private var chatsList: some View {
    if values.chatGroups.isEmpty {
      NessaEmptyPlace(
        icon: .chat,
        title: "No chats yet",
        subtitle: "Chats started in \(values.name) will appear here."
      )
    } else {
      ScrollView {
        VStack(alignment: .leading, spacing: metrics.groupGap) {
          if let coordinator = values.chatGroups.coordinator {
            Button {
              actions.openCoordinator()
            } label: {
              chatRow(coordinator)
            }
            .buttonStyle(.nessaPress)
          }

          if !values.chatGroups.needsYou.isEmpty {
            NessaFoldingGroup(
              title: "Needs you",
              items: values.chatGroups.needsYou,
              isFoldable: true
            ) { row in
              Button {
                actions.openChat(row.id)
              } label: {
                chatRow(row)
              }
              .buttonStyle(.nessaPress)
            }
          }

          if !values.chatGroups.working.isEmpty {
            NessaFoldingGroup(
              title: "Working",
              items: values.chatGroups.working,
              initialLimit: ProjectChatGroups.initialGroupLimit,
              isFoldable: true,
              showAllLabel: { count in "Show all \(count)" }
            ) { row in
              Button {
                actions.openChat(row.id)
              } label: {
                chatRow(row)
              }
              .buttonStyle(.nessaPress)
            }
          }

          if !values.chatGroups.earlier.isEmpty {
            NessaFoldingGroup(
              title: "Earlier",
              items: values.chatGroups.earlier,
              initialLimit: ProjectChatGroups.initialGroupLimit,
              isFoldable: true,
              showAllLabel: { count in "Show all \(count)" }
            ) { row in
              Button {
                actions.openChat(row.id)
              } label: {
                chatRow(row)
              }
              .buttonStyle(.nessaPress)
            }
          }
        }
        .padding(.horizontal, metrics.pageMargin)
        .padding(.top, NessaSpacing.xs)
        .padding(.bottom, NessaSpacing.xl)
      }
    }
  }

  private func chatRow(_ row: TodayChatRowValue) -> some View {
    NessaListRow(
      title: row.title,
      detail: row.detail,
      isSelected: row.isSelected || row.id == values.selectedChatID
    ) {
      NessaAgentAvatar(
        agent: row.agent,
        progress: row.state.progressMode,
        badge: row.state.badge
      )
    } trailing: {
      NessaCountLabel(row.age)
    }
  }
}

extension ProjectScreen where CoordinatorContent == EmptyView, PlaceContent == EmptyView {
  init(values: ProjectValues, actions: ProjectActions) {
    self.init(
      values: values,
      actions: actions,
      coordinatorContent: { EmptyView() },
      placeContent: { _ in EmptyView() }
    )
  }
}

// MARK: - Previews

#if DEBUG
private enum ProjectPreviewFixtures {
  static let gateway = GatewayID.standIn("preview")
  static let projectID = GatewayItemID(gateway: gateway, raw: "proj-ios")

  static func sampleValues(
    tab: ProjectPlaceTab,
    workingCount: Int,
    hasRepository: Bool = true
  ) -> ProjectValues {
    let coordinator = TodayChatRowValue(
      id: GatewayItemID(gateway: gateway, raw: "coord"),
      title: "Coordinator",
      detail: "Tracking 4 active slices",
      age: "now",
      agent: "claude",
      state: .working(done: 3, total: 5)
    )
    let needsYou = TodayChatRowValue(
      id: GatewayItemID(gateway: gateway, raw: "ask-1"),
      title: "Approve migration?",
      detail: "Waiting on your choice",
      age: "2m",
      agent: "codex",
      state: .asks
    )
    let working = (0..<workingCount).map { index in
      TodayChatRowValue(
        id: GatewayItemID(gateway: gateway, raw: "work-\(index)"),
        title: "Feature slice \(index + 1)",
        detail: "Writing SwiftUI views",
        age: "\(index + 1)m",
        agent: index % 2 == 0 ? "claude" : "gemini",
        state: .working(done: (index % 4) + 1, total: 5)
      )
    }
    let earlier = [
      TodayChatRowValue(
        id: GatewayItemID(gateway: gateway, raw: "done-1"),
        title: "Token audit",
        detail: "Merged to ios-v2",
        age: "2h",
        agent: "claude",
        state: .done
      )
    ]

    return ProjectValues(
      id: projectID,
      name: "nessa-ios",
      folder: "~/nessalabs/nessa-ios",
      hasRepository: hasRepository,
      selectedTab: tab,
      chatGroups: ProjectChatGroups(
        coordinator: coordinator,
        needsYou: workingCount > 0 ? [needsYou] : [],
        working: working,
        earlier: earlier
      )
    )
  }
}

#Preview("Project — Phone Chats (Dark)") {
  ProjectScreen(
    values: ProjectPreviewFixtures.sampleValues(tab: .chats, workingCount: 1),
    actions: ProjectActions(back: {})
  )
  .preferredColorScheme(.dark)
}

#Preview("Project — Phone Coordinator (Light)") {
  ProjectScreen(
    values: ProjectPreviewFixtures.sampleValues(tab: .coordinator, workingCount: 1),
    actions: ProjectActions(back: {})
  )
  .preferredColorScheme(.light)
}

#Preview("Project — Duo 20 Agents (Dark)") {
  ProjectScreen(
    values: ProjectPreviewFixtures.sampleValues(tab: .chats, workingCount: 20),
    actions: ProjectActions()
  )
  .environment(\.nessaScreenPlacement, .list)
  .environment(\.nessaMetrics, .duo)
  .preferredColorScheme(.dark)
}
#endif
