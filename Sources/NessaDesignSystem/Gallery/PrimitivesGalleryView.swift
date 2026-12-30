#if DEBUG
import SwiftUI

/// Debug-only showcase of all Nessa design-system primitives across Phone/Duo metrics,
/// dark/light appearances, and large Dynamic Type sizes.
public struct PrimitivesGalleryView: View {
  private enum MetricsChoice: String, CaseIterable, Hashable {
    case phone = "Phone"
    case duo = "Duo"

    var metrics: NessaMetrics { self == .phone ? .phone : .duo }
  }

  private enum SegmentDemo: String, CaseIterable, Hashable {
    case files = "Files"
    case guide = "Guide"
    case checks = "Checks"
  }

  @State private var metricsChoice: MetricsChoice
  @State private var selectedIconFilter = true
  @State private var selectedSegment: SegmentDemo = .files
  @State private var selectedRowIndex = 0
  @State private var searchQuery = "NessaDesignSystem"
  @State private var emptyQuery = ""
  @State private var alertsEnabled = true
  @State private var soundEnabled = false
  @State private var stackTaps = 0

  public init(initialMetrics: NessaMetrics = .phone) {
    _metricsChoice = State(initialValue: initialMetrics == .duo ? .duo : .phone)
  }

  public var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: metricsChoice.metrics.groupGap) {
        NessaSegments(options: MetricsChoice.allCases, selection: $metricsChoice) { $0.rawValue }

        iconButtonsSection
        mainButtonsSection
        segmentsSection
        listRowsSection
        cardsSection
        fieldsSection
        progressAndAvatarsSection
        avatarStackSection
        groupTitlesSection
        switchesSection
        emptyPlaceSection
      }
      .padding(.horizontal, metricsChoice.metrics.pageMargin)
      .padding(.vertical, NessaSpacing.md)
    }
    .background(NessaColor.ground)
    .environment(\.nessaMetrics, metricsChoice.metrics)
    .navigationTitle("Primitives")
  }

  // MARK: - Sections

  private var iconButtonsSection: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      NessaGroupTitle("Icon buttons", count: 3)
      NessaCard {
        HStack(spacing: NessaSpacing.md) {
          NessaIconButton(.search, variant: .quiet, accessibilityLabel: "Search") {}
          NessaIconButton(.plus, variant: .filled, accessibilityLabel: "New chat") {}
          NessaIconButton(
            .filter,
            variant: selectedIconFilter ? .selected : .filled,
            accessibilityLabel: "Filter"
          ) {
            selectedIconFilter.toggle()
          }
          NessaIconButton(.close, variant: .filled, accessibilityLabel: "Disabled close") {}
            .disabled(true)
        }
      }
    }
  }

  private var mainButtonsSection: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      NessaGroupTitle("Main buttons & pair")
      NessaCard {
        VStack(spacing: NessaSpacing.sm) {
          NessaMainButton("Send answer", variant: .primary) {}
          NessaMainButton("Review changes", variant: .quiet, icon: .diff) {}
          NessaButtonPair(
            secondaryTitle: "Cancel",
            secondaryAction: {},
            primaryTitle: "Merge",
            primaryAction: {}
          )
        }
      }
    }
  }

  private var segmentsSection: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      NessaGroupTitle("Segments")
      NessaCard {
        VStack(alignment: .leading, spacing: NessaSpacing.xs) {
          NessaSegments(options: SegmentDemo.allCases, selection: $selectedSegment) { $0.rawValue }
          Text("Selected: \(selectedSegment.rawValue)")
            .nessaFont(.secondLine)
            .foregroundStyle(NessaColor.quietInk)
        }
      }
    }
  }

  private var listRowsSection: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      NessaGroupTitle("List rows", count: 3)
      VStack(spacing: NessaSpacing.xs) {
        Button {
          selectedRowIndex = 0
        } label: {
          NessaListRow(
            title: "Build design primitives",
            detail: "3 of 5 steps completed",
            trailingText: "2m",
            isSelected: selectedRowIndex == 0
          ) {
            NessaAgentAvatar(agent: "claude", progress: .steps(done: 3, total: 5))
          }
        }
        .buttonStyle(.plain)

        Button {
          selectedRowIndex = 1
        } label: {
          NessaListRow(
            title: "Approve migration plan",
            detail: "Waiting for your answer",
            trailingText: "5m",
            isSelected: selectedRowIndex == 1
          ) {
            NessaAgentAvatar(agent: "antigravity", badge: .asks)
          }
        }
        .buttonStyle(.plain)

        Button {
          selectedRowIndex = 2
        } label: {
          NessaListRow(
            title: "Appearance",
            trailingText: "System",
            isSelected: selectedRowIndex == 2
          )
        }
        .buttonStyle(.plain)
      }
    }
  }

  private var cardsSection: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      NessaGroupTitle("Cards")
      VStack(spacing: NessaSpacing.sm) {
        NessaCard {
          VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
            Text("Default card")
              .nessaFont(.textSemibold)
              .foregroundStyle(NessaColor.ink)
            Text("Uses NessaColor.surface and metrics.cardRadius with no outline.")
              .nessaFont(.secondLine)
              .foregroundStyle(NessaColor.quietInk)
          }
        }

        NessaCard(cornerRadius: metricsChoice.metrics.questionCardRadius) {
          VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
            Text("Question card radius")
              .nessaFont(.question)
              .foregroundStyle(NessaColor.ink)
            Text("Overrides radius with metrics.questionCardRadius.")
              .nessaFont(.secondLine)
              .foregroundStyle(NessaColor.quietInk)
          }
        }
      }
    }
  }

  private var fieldsSection: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      NessaGroupTitle("Fields")
      VStack(spacing: NessaSpacing.xs) {
        NessaField(
          "Search chats",
          text: $searchQuery,
          leadingIcon: .search,
          clearAccessibilityLabel: "Clear search"
        )
        NessaField("Filter by branch", text: $emptyQuery, leadingIcon: .branch)
      }
    }
  }

  private var progressAndAvatarsSection: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      NessaGroupTitle("Progress rings & agent avatars")
      NessaCard {
        VStack(alignment: .leading, spacing: NessaSpacing.md) {
          HStack(spacing: NessaSpacing.md) {
            NessaProgressRing(mode: .steps(done: 1, total: 4))
              .frame(width: 32, height: 32)
            NessaProgressRing(mode: .steps(done: 3, total: 4))
              .frame(width: 32, height: 32)
            NessaProgressRing(mode: .indeterminate)
              .frame(width: 32, height: 32)
          }

          HStack(spacing: NessaSpacing.md) {
            NessaAgentAvatar(agent: "claude", progress: .steps(done: 3, total: 5))
            NessaAgentAvatar(agent: "codex", progress: .indeterminate)
            NessaAgentAvatar(agent: "antigravity", badge: .asks)
            NessaAgentAvatar(agent: "kiro", badge: .done)
            NessaAgentAvatar(agent: nil)
          }
        }
      }
    }
  }

  private var avatarStackSection: some View {
    let agents = ["claude", "codex", "antigravity", "kiro", "opencode"]
    let items = (0..<16).map { index in
      NessaAvatarStack.Item(
        id: "gallery-\(index)",
        agent: agents[index % agents.count],
        progress: index == 0 ? .steps(done: 2, total: 4) : nil
      )
    }

    return VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      NessaGroupTitle("Avatar stack")
      NessaCard {
        HStack {
          NessaAvatarStack(
            items: items,
            accessibilityLabel: "Show 16 active agents"
          ) {
            stackTaps += 1
          }
          Spacer(minLength: NessaSpacing.xs)
          if stackTaps > 0 {
            NessaCountLabel("Tapped \(stackTaps)×")
          }
        }
      }
    }
  }

  private var groupTitlesSection: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      NessaGroupTitle("Group titles & count labels", count: 12)
      NessaCard {
        HStack(spacing: NessaSpacing.sm) {
          NessaCountLabel("4m ago")
          NessaCountLabel("+13", style: .pill)
          NessaCountLabel(8, style: .pill)
        }
      }
    }
  }

  private var switchesSection: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      NessaGroupTitle("Switches")
      NessaCard {
        VStack(spacing: NessaSpacing.sm) {
          NessaSwitch(
            "Question alerts",
            detail: "Notify when an agent asks for input",
            isOn: $alertsEnabled
          )
          NessaSwitch("Completion sound", isOn: $soundEnabled)
        }
      }
    }
  }

  private var emptyPlaceSection: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      NessaGroupTitle("Empty place")
      NessaCard {
        NessaEmptyPlace(
          icon: .terminal,
          title: "No terminals running",
          subtitle: "Start a terminal on your workstation to inspect output here.",
          actionTitle: "New terminal"
        ) {}
      }
    }
  }
}

// MARK: - Previews

#Preview("Primitives — Dark (Phone)") {
  NavigationStack {
    PrimitivesGalleryView(initialMetrics: .phone)
  }
  .preferredColorScheme(.dark)
}

#Preview("Primitives — Light (Phone)") {
  NavigationStack {
    PrimitivesGalleryView(initialMetrics: .phone)
  }
  .preferredColorScheme(.light)
}

#Preview("Primitives — Dark (Duo)") {
  NavigationStack {
    PrimitivesGalleryView(initialMetrics: .duo)
  }
  .preferredColorScheme(.dark)
}

#Preview("Primitives — Light (Duo)") {
  NavigationStack {
    PrimitivesGalleryView(initialMetrics: .duo)
  }
  .preferredColorScheme(.light)
}

#Preview("Primitives — Accessibility XXL") {
  NavigationStack {
    PrimitivesGalleryView(initialMetrics: .phone)
  }
  .environment(\.dynamicTypeSize, .accessibility3)
  .preferredColorScheme(.dark)
}
#endif
