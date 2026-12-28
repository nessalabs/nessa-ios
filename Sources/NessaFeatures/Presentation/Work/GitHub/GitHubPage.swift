import NessaDesignSystem
import SwiftUI

/// A project’s pull requests and issues.
struct GitHubPage: View {
  let context: ProjectPageContext
  @State private var model: GitHubPageModel
  @State private var writing = false

  init(context: ProjectPageContext) {
    self.context = context
    _model = State(initialValue: GitHubPageModel(context: context))
  }

  var body: some View {
    LoadedView(state: model.feed, retry: { Task { await model.load() } }) { feed in
      if model.pulls.isEmpty, model.issues.isEmpty {
        WorkNotice("Nothing open on GitHub")
      } else {
        list(cut: feed.truncated)
      }
    }
    .toolbar { if context.active, model.repository != nil { newIssue } }
    .sheet(isPresented: $writing) {
      NewIssueSheet { title, body in
        let made = try await model.open(title, body: body)
        context.place.open(.issue(made.item, project: context.project.channelId))
      }
    }
    .task(id: Reading(active: context.active, connected: context.place.store.connected)) {
      if context.active { await model.load() }
    }
  }

  private struct Reading: Equatable {
    let active: Bool
    let connected: Bool
  }

  private func list(cut: Bool) -> some View {
    ScrollView {
      LazyVStack(spacing: 0) {
        if !model.pulls.isEmpty {
          WorkGroupTitle("Pull requests")
          ForEach(model.pulls) { pull in
            let place = ProjectPlace.pull(pull.item, project: context.project.channelId)
            Button { context.place.open(place) } label: {
              WorkRow(
                pull.title, detail: pull.standing.text, chosen: context.place.shown == place,
                detailInk: pull.standing.tone.ink
              ) {
                NessaIcon(.pull, size: WorkStyle.rowIcon).foregroundStyle(pull.state.ink)
              }
            }
            .buttonStyle(.nessaPress)
          }
        }
        if !model.issues.isEmpty {
          WorkGroupTitle("Issues")
          ForEach(model.issues) { issue in
            let place = ProjectPlace.issue(issue.item, project: context.project.channelId)
            Button { context.place.open(place) } label: {
              WorkRow(issue.title, detail: Self.line(issue), chosen: context.place.shown == place) {
                NessaIcon(.issue, size: WorkStyle.rowIcon).foregroundStyle(WorkStyle.addedInk)
              }
            }
            .buttonStyle(.nessaPress)
          }
        }
        if cut {
          Text("Only the newest are here. GitHub has the rest.")
            .font(WorkStyle.group)
            .foregroundStyle(WorkStyle.faintInk)
            .padding(WorkStyle.rowInset)
        }
      }
      .padding(.horizontal, NessaSpacing.xs)
      .padding(.bottom, NessaSpacing.md)
    }
    .refreshable { await model.load() }
    .messagesScrollEdges()
  }

  /// "#3088, bug, 2h".
  private static func line(_ issue: GitHubIssue) -> String {
    (["#\(issue.item.number)"] + issue.labels.prefix(1)
      + [RelativeAge.short(sinceMs: issue.updatedAtMs)]).joined(separator: ", ")
  }

  private var newIssue: some ToolbarContent {
    ToolbarItem(placement: .automatic) {
      Button { writing = true } label: {
        NessaIcon(.plus, size: WorkStyle.rowIcon).foregroundStyle(WorkStyle.ink)
      }
      .buttonStyle(.nessaPress)
      .accessibilityLabel("New issue")
    }
  }
}
