import NessaDesignSystem
import SwiftUI

/// One pull request: what it does, its checks, its reviews, and merging it.
struct PullScreen: View {
  let context: WorkContext
  let item: GitHubItem
  let project: String?
  @State private var model: PullModel
  @State private var comments: GitHubCommentsModel
  @State private var confirming = false
  @State private var commenting = false
  @Environment(\.openURL) private var openURL

  init(context: WorkContext, item: GitHubItem, project: String?) {
    self.context = context
    self.item = item
    self.project = project
    _model = State(initialValue: PullModel(context: context, item: item))
    _comments = State(
      initialValue: GitHubCommentsModel(port: context.work.github, item: item))
  }

  var body: some View {
    WorkScreen(title: "Pull request", detail: item.repository.name, actions: actions) {
      LoadedView(state: model.detail, retry: { Task { await model.load() } }) { detail in
        ScrollView {
          PullContent(detail: detail, model: model, comments: comments) {
            context.open(.pullFiles(item))
          }
        }
        .refreshable { await read() }
        .messagesScrollEdges()
      }
    } foot: {
      if let detail = model.detail.value { foot(detail) }
    }
    .alert(
      "Not merged",
      isPresented: Binding(
        get: { model.mergeFailure != nil }, set: { if !$0 { model.mergeFailure = nil } })
    ) {
      Button("OK") {}
    } message: {
      Text(model.mergeFailure ?? "")
    }
    .sheet(isPresented: $commenting) { CommentSheet(model: comments) }
    .sensoryFeedback(.success, trigger: model.detail.value?.mergeState == .merged) { before, now in
      !before && now && model.merging
    }
    .task(id: context.store.connected) { await read() }
  }

  /// Everything on the page at once; the files need the pull request's commit first.
  private func read() async {
    async let said: Void = comments.load()
    await model.load()
    await model.readFiles()
    await said
  }

  private var actions: [WorkAction] {
    guard let detail = model.detail.value else { return [] }
    return [
      WorkAction("Comment", icon: .chat) { commenting = true },
      WorkAction("Open on GitHub", icon: .link, enabled: detail.pull.url != nil) {
        if let url = detail.pull.url { openURL(url) }
      },
    ]
  }

  @ViewBuilder private func foot(_ detail: GitHubPullDetail) -> some View {
    let state = detail.mergeState
    VStack(spacing: NessaSpacing.xs) {
      if case .blocked(let reason) = state {
        Text(reason).font(WorkStyle.rowDetail).foregroundStyle(WorkStyle.quietInk)
      }
      WorkButtonRow {
        if project != nil, state != .merged, state != .closed {
          Button("Ask for a change") { ask(detail.pull) }
            .buttonStyle(WorkButtonStyle())
        }
        switch state {
        case .merged, .closed:
          Text(state == .merged ? "Merged into \(detail.pull.base)" : "Closed")
            .font(WorkStyle.button)
            .foregroundStyle(detail.pull.state.ink)
            .frame(maxWidth: .infinity, minHeight: WorkStyle.buttonHeight)
        case .ready, .checking, .blocked:
          Button(model.merging ? "Merging" : state == .checking ? "Checking" : "Merge") {
            confirming = true
          }
          .buttonStyle(WorkButtonStyle(primary: true))
          .disabled(state != .ready || model.merging || !context.store.connected)
          .confirmationDialog(
            "Merge #\(String(item.number)) into \(detail.pull.base)?",
            isPresented: $confirming, titleVisibility: .visible
          ) {
            ForEach(detail.methods, id: \.self) { method in
              Button(method.name) { Task { await model.merge(by: method) } }
            }
          } message: {
            let line = detail.pull.checksLine
            if line.tone == .bad || line.tone == .waiting {
              Text(line.text)
            }
          }
        }
      }
    }
    .workFoot()
  }

  private func ask(_ pull: GitHubPull) {
    context.open(
      .newChat(
        project: project, draft: GitHubText.question("", about: item, pull: true, title: pull.title))
    )
  }
}

private struct PullContent: View {
  let detail: GitHubPullDetail
  let model: PullModel
  let comments: GitHubCommentsModel
  let openFiles: () -> Void

  var body: some View {
    let pull = detail.pull
    VStack(alignment: .leading, spacing: GitHubStyle.sectionGap) {
      VStack(alignment: .leading, spacing: NessaSpacing.xs) {
        Text(pull.title)
          .font(GitHubStyle.title)
          .foregroundStyle(WorkStyle.ink)
          .accessibilityAddTraits(.isHeader)
        Text(
          "#\(String(pull.item.number)) by \(GitHubText.person(pull.author)), \(pull.branch) into \(pull.base)"
        )
        .font(WorkStyle.rowDetail)
        .foregroundStyle(WorkStyle.quietInk)
      }
      .textSelection(.enabled)
      GitHubBody(text: detail.body, cut: detail.bodyCut)
      Button(action: openFiles) { files(pull) }.buttonStyle(.nessaPress)
      if !pull.checkRuns.isEmpty { GitHubChecks(checks: pull.checkRuns) }
      let reviewers = GitHubReviewer.all(in: detail.reviews)
      if !reviewers.isEmpty { GitHubReviews(reviewers: reviewers, cut: detail.reviewsCut) }
      GitHubComments(model: comments)
    }
    .padding(.horizontal, MessagesStyle.horizontal)
    .padding(.top, NessaSpacing.xs)
    .padding(.bottom, NessaSpacing.lg)
  }

  private func files(_ pull: GitHubPull) -> some View {
    HStack(spacing: NessaSpacing.xs) {
      NessaIcon(.diff, size: WorkStyle.rowIcon).foregroundStyle(WorkStyle.quietInk)
      NessaNameAndEnd(gap: NessaSpacing.xs) {
        Text(count).font(WorkStyle.rowTitle).foregroundStyle(WorkStyle.ink)
          .frame(maxWidth: .infinity, alignment: .leading)
        WorkCounts(additions: pull.additions, deletions: pull.deletions)
      }
      NessaIcon(.chevronRight, size: GitHubStyle.disclosure).foregroundStyle(WorkStyle.faintInk)
    }
    .padding(.horizontal, NessaSpacing.md)
    .padding(.vertical, NessaSpacing.xs)
    .frame(minHeight: GitHubStyle.card)
    .background(
      WorkStyle.cardFill,
      in: RoundedRectangle(cornerRadius: WorkStyle.cardRadius, style: .continuous)
    )
    .contentShape(Rectangle())
  }

  private var count: String {
    guard model.filesWhole, let files = model.files.value else { return "Files changed" }
    return files.count == 1 ? "1 file changed" : "\(files.count) files changed"
  }
}

/// Writing a comment on a pull request, whose foot holds its two decisions instead.
private struct CommentSheet: View {
  @Bindable var model: GitHubCommentsModel
  @FocusState private var focused: Bool
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: NessaSpacing.sm) {
          TextField("Add a comment", text: $model.draft, axis: .vertical)
            .font(WorkStyle.body)
            .foregroundStyle(WorkStyle.ink)
            .focused($focused)
          if let failure = model.failure {
            Text(failure).font(WorkStyle.rowDetail).foregroundStyle(WorkStyle.removedInk)
          }
        }
        .padding(WorkStyle.horizontal)
      }
      .background(NessaColor.background)
      .navigationTitle("Comment")
      .nessaInlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Send") {
            Task {
              model.failure = nil
              await model.send()
              if model.failure == nil, model.draft.isEmpty { dismiss() }
            }
          }
          .disabled(
            model.sending
              || model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
      }
    }
    .presentationDetents([.medium, .large])
    .preferredColorScheme(.dark)
    .onAppear { focused = true }
  }
}
