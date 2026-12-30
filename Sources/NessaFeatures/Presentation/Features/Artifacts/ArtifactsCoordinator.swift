import NessaDesignSystem
import SwiftUI

/// The Artifacts tab: the lists of every connected project, and of what is in none, read part by
/// part and shown as one, newest first.
struct ArtifactsCoordinator: View {
  let gateways: GatewaysViewModel
  let workForStore: (MessagesViewModel) -> ProjectWork
  /// The page is in view: it is read when it comes there, and not before.
  var isShown = true
  var selectedArtifactID: GatewayItemID? = nil
  let onOpenArtifact: (ArtifactTileValue) -> Void

  @State private var gathered: [ProjectList] = []
  @State private var filter = ArtifactListFilter()
  @State private var searchQuery = ""

  /// What one project made, read under one delivery scope of its computer.
  @MainActor private final class ProjectList {
    let gateway: GatewayID
    let scope: Int?
    let project: NessaChannel?
    let port: any ArtifactsGateway
    let model: ArtifactsModel
    init(
      gateway: GatewayID, scope: Int?, project: NessaChannel?, port: any ArtifactsGateway,
      model: ArtifactsModel
    ) {
      self.gateway = gateway
      self.scope = scope
      self.project = project
      self.port = port
      self.model = model
    }
    var id: String { project?.channelId ?? "" }
    func read() async { await model.read(ArtifactFilter(sort: .newest), from: port, in: id) }
    func readMore() async { await model.readMore(from: port, in: id) }
  }

  /// What was read under another scope is never shown again, not even until the next read.
  private var lists: [ProjectList] {
    let scopes = gateways.gatewayScopeRevisions
    return gathered.filter { $0.scope == scopes[$0.gateway] }
  }

  var body: some View {
    let sources = lists.map {
      ArtifactsAggregator.SourceResult(
        gateway: $0.gateway, projectID: $0.project?.channelId,
        projectName: $0.project?.name ?? "Not in a project", items: $0.model.items.value ?? [])
    }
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
      more: more,
      isLoading: lists.contains { if case .loading = $0.model.items { true } else { false } },
      errorMessage: failure,
      actions: ArtifactsActions(
        openArtifact: onOpenArtifact,
        readMore: { await all { await $0.readMore() } },
        refresh: { await all { await $0.read() } }
      )
    ) { tile in
      if let list = lists.first(where: {
        $0.gateway == tile.gateway && $0.project?.channelId == tile.projectID
      }), let artifact = list.model.items.value?.first(where: { $0.id == tile.artifactID }) {
        ArtifactPicture(artifact: artifact, port: list.port)
      }
    }
    .task(id: loadKey) {
      guard isShown else { return }
      gather()
      await all { await $0.read() }
    }
  }

  private struct LoadKey: Hashable {
    let isShown: Bool
    let filter: ComputerFilter
    let scopeRevisions: [GatewayID: Int]
    /// By name, which the tiles and the filter say.
    let projects: [GatewayItemID: String]
    /// What wasn’t read while a computer was away is read once it is back.
    let connected: Set<GatewayID>
  }

  private var loadKey: LoadKey {
    LoadKey(
      isShown: isShown,
      filter: gateways.shownFilter,
      scopeRevisions: gateways.gatewayScopeRevisions,
      projects: Dictionary(
        gateways.projects.flatMap(\.channels).map { ($0.id, $0.value.name) },
        uniquingKeysWith: { first, _ in first }),
      connected: Set(gateways.activeDestinations.filter { $0.store.connected }.map(\.gateway))
    )
  }

  private var more: ArtifactsMore? {
    let unread = lists.filter(\.model.hasMore)
    guard !unread.isEmpty else { return nil }
    if unread.contains(where: \.model.stuck) { return .stuck }
    return .after(lists.reduce(0) { $0 + ($1.model.items.value?.count ?? 0) })
  }

  /// Why some of the lists, or all of them, couldn’t be read.
  private var failure: String? {
    lists.compactMap { list -> String? in
      if case .failed(let reason) = list.model.items { return reason }
      return nil
    }.first
  }

  /// The lists there are to read; one that was read before keeps what it has.
  private func gather() {
    let shown = gateways.shownFilter
    let (before, scopes) = (lists, gateways.gatewayScopeRevisions)
    gathered = gateways.activeDestinations.filter { shown.shows($0.gateway) }.flatMap { owner in
      guard let port = workForStore(owner.store).artifacts else { return [ProjectList]() }
      let projects = owner.store.channels.filter { !$0.channelId.isEmpty }
      return ([nil] + projects).map { project in
        let kept = before.first {
          $0.gateway == owner.gateway && $0.project?.channelId == project?.channelId
        }
        return ProjectList(
          gateway: owner.gateway, scope: scopes[owner.gateway], project: project, port: port,
          model: kept?.model ?? ArtifactsModel())
      }
    }
  }

  private func all(_ read: @escaping @MainActor (ProjectList) async -> Void) async {
    await withTaskGroup(of: Void.self) { group in
      for list in lists { group.addTask { await read(list) } }
    }
  }
}
