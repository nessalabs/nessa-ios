#if DEBUG
import SwiftUI

/// Debug-only showcase of all Nessa design-system composites across Phone/Duo metrics,
/// dark/light appearances, and large Dynamic Type sizes.
public struct CompositesGalleryView: View {
  private enum MetricsChoice: String, CaseIterable, Hashable {
    case phone = "Phone"
    case duo = "Duo"

    var metrics: NessaMetrics { self == .phone ? .phone : .duo }
  }

  private enum HomeTab: Hashable {
    case today, projects, tasks, artifacts
  }

  private enum ProjectPlace: Hashable {
    case coordinator, chats, files, github, terminal, browser, handoffs
  }

  private struct DemoSession: Identifiable {
    let id: String
    let title: String
    let detail: String
    let age: String
    let agent: String?
  }

  @State private var metricsChoice: MetricsChoice
  @State private var homeTab: HomeTab = .today
  @State private var projectPlace: ProjectPlace = .coordinator
  @State private var sidePlace: ProjectPlace = .chats
  @State private var draft = ""
  @State private var terminalDraft = "swift test"
  @State private var sheetExpanded = false
  @State private var selectedOption: String? = "keep"

  public init(initialMetrics: NessaMetrics = .phone) {
    _metricsChoice = State(initialValue: initialMetrics == .duo ? .duo : .phone)
  }

  public var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: metricsChoice.metrics.groupGap) {
        NessaSegments(options: MetricsChoice.allCases, selection: $metricsChoice) { $0.rawValue }

        bottomBarSection
        projectTabsSection
        sideIconsSection
        messageBoxSection
        stepListSection
        propertyListSection
        sheetFrameSection
        foldingGroupSection
        optionListSection
      }
      .padding(.horizontal, metricsChoice.metrics.pageMargin)
      .padding(.vertical, NessaSpacing.md)
    }
    .background(NessaColor.ground)
    .environment(\.nessaMetrics, metricsChoice.metrics)
    .navigationTitle("Composites")
  }

  // MARK: - Sections

  private var bottomBarSection: some View {
    let items: [NessaBottomBar<HomeTab>.Item] = [
      .init(id: .today, title: "Today", icon: .agents, badgeCount: 2),
      .init(id: .projects, title: "Projects", icon: .folder),
      .init(id: .tasks, title: "Tasks", icon: .tasks),
      .init(id: .artifacts, title: "Artifacts", icon: .artifact),
    ]

    return VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      NessaGroupTitle("Bottom bar")
      NessaBottomBar(items: items, selection: $homeTab) {}
    }
  }

  private var projectTabsSection: some View {
    let items: [NessaProjectTabs<ProjectPlace>.Item] = [
      .init(id: .coordinator, title: "Coordinator", icon: .agents),
      .init(id: .chats, title: "Chats", icon: .chats),
      .init(id: .files, title: "Files", icon: .file),
      .init(id: .github, title: "GitHub", icon: .pull),
      .init(id: .terminal, title: "Terminal", icon: .terminal),
      .init(id: .browser, title: "Browser", icon: .site),
      .init(id: .handoffs, title: "Handoffs", icon: .handoff),
    ]

    return VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      NessaGroupTitle("Project tabs")
      NessaProjectTabs(items: items, selection: $projectPlace)
    }
  }

  private var sideIconsSection: some View {
    let places: [(ProjectPlace, String, NessaIconName)] = [
      (.chats, "Chats", .chat), (.files, "Files", .folder), (.github, "GitHub", .pull),
      (.terminal, "Terminal", .terminal),
    ]

    return VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      NessaGroupTitle("Right edge (open Duo)")
      NessaCard {
        HStack {
          Text("The opened thing")
            .nessaFont(.secondLine)
            .foregroundStyle(NessaColor.quietInk)
          Spacer()
          NessaEdgeRail(
            places: places.map { place in
              NessaAction(place.1, icon: place.2, chosen: place.0 == sidePlace) {
                sidePlace = place.0
              }
            },
            actions: [
              NessaAction("Chat details", icon: .details) {},
              NessaAction("Expand", icon: .expand) {},
            ])
        }
        .frame(height: 420)
      }
    }
  }

  private var messageBoxSection: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      NessaGroupTitle("Message box")
      VStack(spacing: NessaSpacing.xs) {
        NessaMessageBox(
          placeholder: "Message",
          text: $draft,
          onAttach: {},
          onVoice: {},
          onSend: {}
        )
        NessaMessageBox(
          placeholder: "Run command",
          text: $terminalDraft,
          mode: .singleLine,
          onSend: {}
        )
      }
    }
  }

  private var stepListSection: some View {
    let steps: [NessaStepList.Step] = [
      .init(id: "1", title: "Define semantic tokens", detail: "Dark and light appearances", status: .done),
      .init(id: "2", title: "Create primitives", status: .done),
      .init(id: "3", title: "Build composites", detail: "9 shared composites", status: .working),
      .init(id: "4", title: "Assemble adaptive layouts", status: .coming),
    ]

    return VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      NessaGroupTitle("Step list")
      VStack(spacing: NessaSpacing.sm) {
        NessaCard {
          NessaStepList(steps: steps, style: .compact)
        }
        NessaCard {
          NessaStepList(steps: steps, style: .full)
        }
      }
    }
  }

  private var propertyListSection: some View {
    let items: [NessaPropertyItem] = [
      .init(id: "project", label: "Project", value: "nessa-ios", showsChevron: true),
      .init(id: "agent", label: "Agent", value: "Claude", showsChevron: true),
      .init(id: "branch", label: "Branch", value: "ios-v2"),
    ]

    return VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      NessaGroupTitle("Property list")
      NessaPropertyList(items: items) { _ in }
    }
  }

  private var sheetFrameSection: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      NessaGroupTitle("Sheet frame")
      NessaSheetFrame(
        title: "Tool calls",
        subtitle: "Read 5 files, ran 2 checks",
        isExpanded: sheetExpanded,
        onToggleExpand: { sheetExpanded.toggle() },
        onClose: {}
      ) {
        VStack(spacing: NessaSpacing.xs) {
          NessaListRow(title: "Read Metrics.swift", detail: "207 lines", trailingText: "0.1s")
          NessaListRow(title: "Run verify.sh", detail: "All checks passed", trailingText: "0.9s")
        }
        .padding(NessaSpacing.sm)
      }
    }
  }

  private var foldingGroupSection: some View {
    let sessions: [DemoSession] = (1...7).map { index in
      DemoSession(
        id: "session-\(index)",
        title: "Agent session \(index)",
        detail: "Updating composite views",
        age: "\(index)m",
        agent: index % 2 == 0 ? "codex" : "claude"
      )
    }

    return NessaFoldingGroup(title: "Folding group", items: sessions, initialLimit: 4) { session in
      NessaListRow(title: session.title, detail: session.detail, trailingText: session.age) {
        NessaAgentAvatar(agent: session.agent, progress: .indeterminate)
      }
    }
  }

  private var optionListSection: some View {
    let options: [NessaOptionList<String>.Option] = [
      .init(
        id: "keep",
        title: "Keep current protocol",
        rationale: "Works immediately with neutral fallback marks.",
        isRecommended: true
      ),
      .init(
        id: "wait",
        title: "Wait for server schema update",
        rationale: "Delays UI work until SessionRow adds agent metadata."
      ),
    ]

    return VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      NessaGroupTitle("Option list")
      NessaCard {
        NessaOptionList(options: options, selection: $selectedOption)
      }
    }
  }
}

// MARK: - Previews

#Preview("Composites — Dark (Phone)") {
  NavigationStack {
    CompositesGalleryView(initialMetrics: .phone)
  }
  .preferredColorScheme(.dark)
}

#Preview("Composites — Light (Phone)") {
  NavigationStack {
    CompositesGalleryView(initialMetrics: .phone)
  }
  .preferredColorScheme(.light)
}

#Preview("Composites — Dark (Duo)") {
  NavigationStack {
    CompositesGalleryView(initialMetrics: .duo)
  }
  .preferredColorScheme(.dark)
}

#Preview("Composites — Light (Duo)") {
  NavigationStack {
    CompositesGalleryView(initialMetrics: .duo)
  }
  .preferredColorScheme(.light)
}

#Preview("Composites — Accessibility XXL") {
  NavigationStack {
    CompositesGalleryView(initialMetrics: .phone)
  }
  .environment(\.dynamicTypeSize, .accessibility3)
  .preferredColorScheme(.dark)
}
#endif
