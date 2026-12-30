import NessaDesignSystem
import SwiftUI

/// Coordinates the top-level Artifacts tab: fans out `artifacts.list` across every connected
/// project plus unprojected (`projectId: ""`) on all filtered gateways, merges newest first
/// via ``ArtifactsAggregator``, and hands plain values and closures to ``ArtifactsScreen``.
struct ArtifactsCoordinator: View {
  let gateways: GatewaysViewModel
  let workForStore: (MessagesViewModel) -> ProjectWork
  var selectedArtifactID: GatewayItemID? = nil
  let onOpenArtifact: (ArtifactTileValue) -> Void

  @State private var sources: [ArtifactsAggregator.SourceResult] = []
  @State private var filter = ArtifactListFilter()
  @State private var searchQuery = ""
  @State private var isLoading = false
  @State private var errorMessage: String?

  var body: some View {
    let tiles = ArtifactsAggregator.merge(
      sources,
      selectedID: selectedArtifactID,
      filter: filter,
      query: searchQuery
    )

    ArtifactsScreen(
      tiles: tiles,
      filter: $filter,
      projects: ArtifactsAggregator.projects(in: sources).map { .init(id: $0.id, title: $0.title) },
      searchQuery: $searchQuery,
      isLoading: isLoading && tiles.isEmpty,
      errorMessage: tiles.isEmpty ? errorMessage : nil,
      actions: ArtifactsActions(
        openArtifact: onOpenArtifact,
        refresh: { await loadAllProjects() }
      )
    )
    .task(id: loadKey) {
      await loadAllProjects()
    }
  }

  private struct LoadKey: Hashable {
    let filter: ComputerFilter
    let scopeRevisions: [GatewayID: Int]
    let projectCount: Int
  }

  private var loadKey: LoadKey {
    LoadKey(
      filter: gateways.shownFilter,
      scopeRevisions: gateways.gatewayScopeRevisions,
      projectCount: gateways.projects.flatMap(\.channels).count
    )
  }

  private struct FetchTarget: Sendable {
    let gateway: GatewayID
    let projectID: String?
    let projectName: String
    let port: any ArtifactsGateway
  }

  private func loadAllProjects() async {
    let shown = gateways.shownFilter
    let destinations = gateways.activeDestinations.filter { shown.shows($0.gateway) }

    var targets: [FetchTarget] = []
    for owner in destinations {
      guard let port = workForStore(owner.store).artifacts else { continue }
      // Unprojected artifacts (`projectId: ""` -> "Not in a project").
      targets.append(
        FetchTarget(
          gateway: owner.gateway,
          projectID: nil,
          projectName: "Not in a project",
          port: port
        )
      )
      for channel in owner.store.channels where !channel.channelId.isEmpty {
        targets.append(
          FetchTarget(
            gateway: owner.gateway,
            projectID: channel.channelId,
            projectName: channel.name,
            port: port
          )
        )
      }
    }

    guard !targets.isEmpty else {
      sources = []
      isLoading = false
      errorMessage = nil
      return
    }

    isLoading = true
    errorMessage = nil

    var collected: [ArtifactsAggregator.SourceResult] = []
    var firstFailure: String?

    await withTaskGroup(of: Result<ArtifactsAggregator.SourceResult, any Error>.self) { group in
      for target in targets {
        group.addTask {
          do {
            let page = try await target.port.artifacts(
              in: target.projectID ?? "",
              matching: ArtifactFilter(sort: .newest),
              after: nil
            )
            return .success(
              ArtifactsAggregator.SourceResult(
                gateway: target.gateway,
                projectID: target.projectID,
                projectName: target.projectName,
                items: page.items
              )
            )
          } catch {
            return .failure(error)
          }
        }
      }

      for await outcome in group {
        switch outcome {
        case .success(let result):
          collected.append(result)
        case .failure(let error):
          if firstFailure == nil {
            firstFailure = WorkCopy.reason(error)
          }
        }
      }
    }

    guard !Task.isCancelled else { return }
    sources = collected
    isLoading = false
    if collected.isEmpty, let firstFailure {
      errorMessage = firstFailure
    }
  }
}
