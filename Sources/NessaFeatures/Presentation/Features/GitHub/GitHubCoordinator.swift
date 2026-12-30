import SwiftUI

/// A project's open pull requests and issues. One opened, merged or made elsewhere in the app
/// is right here at once (`GitHubReads`).
struct GitHubCoordinator: View {
  let context: ProjectPageContext

  @State private var model: GitHubPageModel
  @State private var segment: GitHubSegment = .pulls

  init(context: ProjectPageContext) {
    self.context = context
    _model = State(initialValue: GitHubPageModel(context: context))
  }

  var body: some View {
    TimelineView(.everyMinute) { time in
      GitHubScreen(values: values(nowMs: time.date.timeIntervalSince1970 * 1000), actions: actions)
    }
    .task(id: context.place.store.connected) { await model.load() }
  }

  private var project: String { context.project.channelId }
  private var linked: Bool {
    GitHubReads.shared.linked(
      GitHubReads.Project(gateway: context.place.gateway, id: project))
  }

  private func values(nowMs: Double) -> GitHubValues {
    var shown: GitHubItem?
    switch context.place.shown {
    case .pull(let item, _), .issue(let item, _): shown = item
    default: break
    }
    var error: String?
    var isLoading = false
    switch model.feed {
    case .loading where context.place.work.github != nil && !linked:
      error = "This project isn’t on GitHub."
    case .loading: isLoading = true
    case .failed(let reason): error = reason
    case .ready: break
    }
    return GitHubValues(
      repositoryName: model.repository?.name ?? "",
      segment: segment,
      pulls: model.pulls.map {
        GitHubPullRowValue.from($0, nowMs: nowMs, isSelected: $0.item == shown)
      },
      issues: model.issues.map {
        GitHubIssueRowValue.from($0, nowMs: nowMs, isSelected: $0.item == shown)
      },
      isCut: model.feed.value?.truncated == true,
      isLoading: isLoading,
      error: error)
  }

  private var actions: GitHubActions {
    GitHubActions(
      selectSegment: { segment = $0 },
      openPull: { context.place.open(.pull($0, project: project)) },
      openIssue: { context.place.open(.issue($0, project: project)) },
      newIssue: model.repository.map { repository in
        { context.place.open(.newIssue(repository, project: project)) }
      },
      refresh: { await model.load() })
  }
}
