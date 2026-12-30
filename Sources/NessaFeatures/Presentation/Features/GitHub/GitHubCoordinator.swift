import Foundation
import SwiftUI

/// Coordinator that loads repository pulls and issues via ``GitHubGateway``
/// and projects ``GitHubValues`` into ``GitHubScreen``.
struct GitHubCoordinator: View {
  let gateway: any GitHubGateway
  let repository: GitHubRepository
  var selectedItem: GitHubItem? = nil
  let onOpenPull: (GitHubItem) -> Void
  let onOpenIssue: (GitHubItem) -> Void

  @State private var segment: GitHubSegment = .pulls
  @State private var feed: GitHubFeed?
  @State private var isLoading = false
  @State private var error: String?

  var body: some View {
    let nowMs = Date().timeIntervalSince1970 * 1000
    let values = GitHubValues(
      repositoryName: repository.name,
      segment: segment,
      pulls: (feed?.pulls ?? []).map {
        GitHubPullRowValue.from($0, nowMs: nowMs, isSelected: $0.item == selectedItem)
      },
      issues: (feed?.issues ?? []).map {
        GitHubIssueRowValue.from($0, nowMs: nowMs, isSelected: $0.item == selectedItem)
      },
      isLoading: isLoading,
      error: error
    )
    let actions = GitHubActions(
      selectSegment: { segment = $0 },
      openPull: { onOpenPull($0) },
      openIssue: { onOpenIssue($0) },
      refresh: { await loadFeed() }
    )

    GitHubScreen(values: values, actions: actions)
      .task(id: repository.name) {
        await loadFeed()
      }
  }

  private func loadFeed() async {
    isLoading = true
    error = nil
    defer { isLoading = false }
    do {
      feed = try await gateway.feed(of: repository)
    } catch {
      self.error = error.localizedDescription
    }
  }
}

/// Coordinator that loads one pull request and wires confirmed merges via ``GitHubGateway``.
struct PullDetailCoordinator: View {
  let gateway: any GitHubGateway
  let item: GitHubItem?
  var onBack: (() -> Void)? = nil
  let onOpenFile: (String) -> Void

  @State private var detail: GitHubPullDetail?
  @State private var files: [GitHubPullFile] = []
  @State private var isMerging = false
  @State private var error: String?
  @State private var reloadToken = 0

  var body: some View {
    let values = detail.map {
      PullDetailValues.from($0, files: files, isMerging: isMerging, error: error)
    }
    let actions = PullDetailActions(
      back: onBack,
      merge: { method in
        Task { await performMerge(method: method) }
      },
      openFile: { onOpenFile($0) },
      retry: { reloadToken += 1 }
    )

    PullDetailScreen(values: values, actions: actions)
      .task(id: "\(item?.number ?? -1):\(reloadToken)") {
        await loadPull()
      }
  }

  private func loadPull() async {
    guard let item else {
      detail = nil
      files = []
      error = nil
      return
    }
    error = nil
    do {
      async let fetchedDetail = gateway.pull(item)
      async let fetchedFiles = gateway.files(of: item, after: nil)
      detail = try await fetchedDetail
      files = try await fetchedFiles.part.items
    } catch {
      self.error = error.localizedDescription
    }
  }

  private func performMerge(method: GitHubPullDetail.MergeMethod) async {
    guard let item, let head = detail?.head, !isMerging else { return }
    isMerging = true
    error = nil
    defer { isMerging = false }
    do {
      try await gateway.merge(item, head: head, by: method)
      await loadPull()
    } catch {
      self.error = error.localizedDescription
    }
  }
}
