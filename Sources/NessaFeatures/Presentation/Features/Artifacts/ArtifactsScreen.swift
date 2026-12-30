import NessaDesignSystem
import SwiftUI

/// Actions emitted by ``ArtifactsScreen`` to its coordinator.
struct ArtifactsActions {
  let openArtifact: (ArtifactTileValue) -> Void
  let readMore: () async -> Void
  let refresh: () async -> Void
}

/// What is still to be read after the artifacts shown.
enum ArtifactsMore: Equatable {
  /// It is read once the end is on screen; the number is how many were read so far.
  case after(Int)
  /// Reading on failed, and waits to be asked again.
  case stuck
}

/// Pure drawing screen for the top-level Artifacts tab: responsive grid of `NessaCard` tiles
/// from all projects, newest first, with kind filtering, search, and lit active tile state.
struct ArtifactsScreen<Picture: View>: View {
  @Environment(\.nessaMetrics) private var metrics

  let tiles: [ArtifactTileValue]
  @Binding var filter: ArtifactListFilter
  let projects: [NessaFilterSection.Option]
  @Binding var searchQuery: String
  let more: ArtifactsMore?
  let isLoading: Bool
  let errorMessage: String?
  let actions: ArtifactsActions
  @ViewBuilder let picture: (ArtifactTileValue) -> Picture

  @State private var showingSearch = false

  private let columns = [
    GridItem(.adaptive(minimum: ArtifactsStyle.tileWidth), spacing: NessaSpacing.sm, alignment: .top),
  ]

  var body: some View {
    NessaScreenFrame("Artifacts", isTabTitle: true) {
      HStack(spacing: NessaSpacing.xs) {
        NessaIconButton(
          .search,
          variant: showingSearch ? .selected : .filled,
          accessibilityLabel: showingSearch ? "Hide search" : "Search artifacts"
        ) {
          showingSearch.toggle()
          if !showingSearch { searchQuery = "" }
        }

        NessaFilterMenu(
          "Filter artifacts",
          sections: [
            NessaFilterSection(
              "Kind", all: "Every kind",
              options: ArtifactKindBucket.allCases.map { .init(id: $0.rawValue, title: $0.title) },
              selection: $filter.kind),
            NessaFilterSection(
              "Project", all: "Every project", options: projects, selection: $filter.project),
          ])
      }
    } content: {
      ScrollView {
        LazyVStack(alignment: .leading, spacing: NessaSpacing.md) {
          if showingSearch {
            NessaField(
              "Search artifacts",
              text: $searchQuery,
              leadingIcon: .search,
              clearAccessibilityLabel: "Clear artifact search"
            )
          }

          if !tiles.isEmpty, let errorMessage {
            Text("Some artifacts couldn’t be read. \(errorMessage)")
              .nessaFont(.secondLine).foregroundStyle(NessaColor.quietInk)
          }

          if tiles.isEmpty {
            emptyState
          } else {
            LazyVGrid(columns: columns, spacing: NessaSpacing.sm) {
              ForEach(tiles) { tile in
                artifactTileButton(tile)
              }
            }
          }
          if let more { rest(more) }
        }
        .padding(.horizontal, metrics.pageMargin)
        .padding(.top, NessaSpacing.xs)
        .padding(.bottom, NessaSpacing.xl)
      }
      .scrollDismissesKeyboard(.interactively)
      .nessaPullToRefresh { await actions.refresh() }
    }
  }

  @ViewBuilder
  private func rest(_ more: ArtifactsMore) -> some View {
    Group {
      switch more {
      case .after(let count): ProgressView().task(id: count) { await actions.readMore() }
      case .stuck: NessaMainButton("Load more") { Task { await actions.readMore() } }
      }
    }
    .frame(maxWidth: .infinity, minHeight: metrics.minTapTarget)
  }

  @ViewBuilder
  private var emptyState: some View {
    if isLoading {
      NessaLoadingPlace()
    } else if let errorMessage {
      NessaEmptyPlace(
        icon: .artifact,
        title: "Couldn’t load artifacts",
        subtitle: errorMessage,
        actionTitle: "Try again",
        action: { Task { await actions.refresh() } }
      )
    } else if filter.isActive || !searchQuery.isEmpty {
      NessaEmptyPlace(
        icon: .artifact,
        title: "No matching artifacts",
        subtitle: "Try a different filter or search term."
      )
    } else {
      NessaEmptyPlace(
        icon: .artifact,
        title: "No artifacts yet",
        subtitle: "Documents, pages, images, and dashboards made by agents across your projects will appear here."
      )
    }
  }

  private func artifactTileButton(_ tile: ArtifactTileValue) -> some View {
    Button {
      actions.openArtifact(tile)
    } label: {
      NessaCard(padding: NessaSpacing.sm, isSelected: tile.isSelected) {
        VStack(alignment: .leading, spacing: NessaSpacing.sm) {
          picture(tile)
            .frame(maxWidth: .infinity)
            .frame(height: ArtifactsStyle.tilePicture)
            .background(NessaColor.control)
            .clipShape(RoundedRectangle(cornerRadius: NessaRadius.control, style: .continuous))

          VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
            Text(tile.title)
              .nessaFont(.textSemibold)
              .foregroundStyle(NessaColor.ink)
              // Neighbours stay equally tall.
              .lineLimit(2, reservesSpace: true)
              .multilineTextAlignment(.leading)

            HStack(spacing: NessaSpacing.xxs) {
              Text(tile.projectName)
                .nessaFont(.age)
                .foregroundStyle(NessaColor.quietInk)
                .lineLimit(1)
              Spacer(minLength: NessaSpacing.xxs)
              Text(tile.age)
                .nessaFont(.age)
                .foregroundStyle(NessaColor.quietInk)
                .lineLimit(1)
            }
          }
        }
      }
    }
    .buttonStyle(.nessaPress)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(tile.isSelected ? .isSelected : [])
  }
}

// MARK: - Previews

private struct ArtifactsScreenPreview: View {
  @State private var filter = ArtifactListFilter()
  @State private var query = ""

  private var sampleTiles: [ArtifactTileValue] {
    let gw = GatewayID(rawValue: "gw-1")!
    return [
      ArtifactTileValue(
        id: GatewayItemID(gateway: gw, raw: "a-1"),
        artifactID: "a-1",
        gateway: gw,
        title: "Architecture Audit Report",
        name: "audit.md",
        kind: .document,
        projectID: "ios",
        projectName: "nessa-ios",
        age: "5m",
        recordedAtMs: 1_700_000_300_000,
        chatID: "c-1",
        version: 2,
        digest: "sha256:1",
        sizeLabel: "14.2 KB",
        isSelected: true
      ),
      ArtifactTileValue(
        id: GatewayItemID(gateway: gw, raw: "a-2"),
        artifactID: "a-2",
        gateway: gw,
        title: "Latency Dashboard",
        name: "latency.dashboard.json",
        kind: .dashboard,
        projectID: "agent",
        projectName: "nessa-agent",
        age: "1h",
        recordedAtMs: 1_700_000_200_000,
        chatID: "c-2",
        version: 1,
        digest: "sha256:2",
        sizeLabel: "42.0 KB",
        isSelected: false
      ),
    ]
  }

  var body: some View {
    ArtifactsScreen(
      tiles: sampleTiles,
      filter: $filter,
      projects: [.init(id: "ios", title: "nessa-ios")],
      searchQuery: $query,
      more: nil,
      isLoading: false,
      errorMessage: nil,
      actions: ArtifactsActions(openArtifact: { _ in }, readMore: {}, refresh: {})
    ) { NessaIcon($0.icon, size: ArtifactsStyle.tileIcon) }
  }
}

#Preview("ArtifactsScreen — Dark") {
  ArtifactsScreenPreview()
    .preferredColorScheme(.dark)
}

#Preview("ArtifactsScreen — Light") {
  ArtifactsScreenPreview()
    .preferredColorScheme(.light)
}
