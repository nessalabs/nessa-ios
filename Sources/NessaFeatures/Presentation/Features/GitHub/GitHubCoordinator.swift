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
