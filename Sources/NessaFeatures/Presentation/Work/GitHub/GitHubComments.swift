import NessaDesignSystem
import SwiftUI

/// The comments on an issue or pull request.
struct GitHubComments: View {
  let model: GitHubCommentsModel

  var body: some View {
    switch model.comments {
    case .loading: EmptyView()
    case .failed(let reason):
      GitHubRetryLine(reason: reason) { await model.load() }
    case .ready(let comments):
      if !comments.isEmpty {
        GitHubSection(title: "Comments") {
          LazyVStack(alignment: .leading, spacing: NessaSpacing.md) {
            ForEach(comments) { GitHubCommentView(comment: $0) }
            if model.cut { GitHubNote("More comments are on GitHub.") }
          }
          .padding(.top, NessaSpacing.xs)
        }
      }
    }
  }
}

private struct GitHubCommentView: View {
  let comment: GitHubComment

  var body: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
      HStack(alignment: .firstTextBaseline, spacing: NessaSpacing.xs) {
        Text(GitHubText.person(comment.author))
          .font(WorkStyle.rowTitle)
          .foregroundStyle(WorkStyle.ink)
          .lineLimit(1)
        Text(RelativeAge.short(sinceMs: comment.createdAtMs))
          .font(WorkStyle.rowDetail)
          .foregroundStyle(WorkStyle.faintInk)
      }
      .accessibilityElement(children: .combine)
      GitHubBody(text: comment.body)
    }
  }
}
