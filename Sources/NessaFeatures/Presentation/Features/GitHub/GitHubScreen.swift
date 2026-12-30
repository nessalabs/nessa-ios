import NessaDesignSystem
import SwiftUI

/// Repository pull requests and issues screen using `NessaSegments` and `NessaListRow`.
///
/// Pure drawing view: takes only ``GitHubValues`` and ``GitHubActions``.
struct GitHubScreen: View {
  @Environment(\.nessaMetrics) private var metrics

  let values: GitHubValues
  let actions: GitHubActions

  var body: some View {
    let segmentBinding = Binding<GitHubSegment>(
      get: { values.segment },
      set: { actions.selectSegment($0) }
    )

    NessaScreenFrame("GitHub", detail: values.repositoryName) {
      if let newIssue = actions.newIssue {
        NessaIconButton(.plus, variant: .filled, accessibilityLabel: "New issue", action: newIssue)
      }
    } content: {
      VStack(alignment: .leading, spacing: NessaSpacing.sm) {
        NessaSegments(options: GitHubSegment.allCases, selection: segmentBinding) { $0.rawValue }
          .padding(.horizontal, metrics.pageMargin)

        listBody
      }
      .padding(.top, NessaSpacing.xxs)
    }
  }

  @ViewBuilder
  private var listBody: some View {
    if let error = values.error, values.pulls.isEmpty && values.issues.isEmpty {
      NessaEmptyPlace(
        icon: .pull,
        title: "Couldn't load GitHub",
        subtitle: error,
        actionTitle: "Try again",
        action: { Task { await actions.refresh() } }
      )
    } else if values.isLoading && values.pulls.isEmpty && values.issues.isEmpty {
      ProgressView()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    } else {
      switch values.segment {
      case .pulls:
        if values.pulls.isEmpty {
          NessaEmptyPlace(
            icon: .pull,
            title: "No open pull requests",
            subtitle: "Open pull requests in \(values.repositoryName) will appear here.",
            refresh: actions.refresh
          )
        } else {
          ScrollView {
            LazyVStack(spacing: NessaSpacing.rowGap) {
              ForEach(values.pulls) { pull in
                Button {
                  actions.openPull(pull.id)
                } label: {
                  NessaListRow(
                    title: pull.title,
                    detail: ["#\(pull.number)", pull.standing].filter { !$0.isEmpty }
                      .joined(separator: ", "),
                    isSelected: pull.isSelected
                  ) {
                    NessaIcon(.pull, size: NessaIconStyle.row)
                      .foregroundStyle(checksColor(pull.checksState))
                  } trailing: {
                    NessaCountLabel(pull.age)
                  }
                }
                .buttonStyle(.nessaPress)
              }
              if values.isCut { cutNote }
            }
            .padding(.horizontal, metrics.pageMargin)
            .padding(.bottom, NessaSpacing.xl)
          }
          .nessaPullToRefresh {
            await actions.refresh()
          }
        }

      case .issues:
        if values.issues.isEmpty {
          NessaEmptyPlace(
            icon: .issue,
            title: "No open issues",
            subtitle: "Open issues in \(values.repositoryName) will appear here.",
            refresh: actions.refresh
          )
        } else {
          ScrollView {
            LazyVStack(spacing: NessaSpacing.rowGap) {
              ForEach(values.issues) { issue in
                Button {
                  actions.openIssue(issue.id)
                } label: {
                  NessaListRow(
                    title: issue.title,
                    detail: (["#\(issue.number)"] + issue.labels.prefix(1))
                      .joined(separator: ", "),
                    isSelected: issue.isSelected
                  ) {
                    NessaIcon(.issue, size: NessaIconStyle.row)
                      .foregroundStyle(NessaColor.quietInk)
                  } trailing: {
                    NessaCountLabel(issue.age)
                  }
                }
                .buttonStyle(.nessaPress)
              }
              if values.isCut { cutNote }
            }
            .padding(.horizontal, metrics.pageMargin)
            .padding(.bottom, NessaSpacing.xl)
          }
          .nessaPullToRefresh {
            await actions.refresh()
          }
        }
      }
    }
  }

  private var cutNote: some View {
    Text("Only the newest are here. GitHub has the rest.")
      .nessaFont(.secondLine)
      .foregroundStyle(NessaColor.quietInk)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.vertical, NessaSpacing.sm)
  }

  private func checksColor(_ state: GitHubCheck.State) -> Color {
    switch state {
    case .pass: NessaColor.added
    case .fail: NessaColor.removed
    case .pending: NessaColor.warning
    }
  }
}

// MARK: - Previews

#if DEBUG
private enum GitHubPreviewFixtures {
  static let repo = GitHubRepository("nessalabs/nessa-ios")!
  static let samplePulls: [GitHubPullRowValue] = [
    GitHubPullRowValue(
      id: GitHubItem(repository: repo, number: 74),
      number: 74,
      title: "Rebuild design tokens and layout shells",
      author: "Varuas37",
      branchSummary: "ios-v2 → main",
      stateLabel: "Open",
      checksState: .pass,
      additions: 842,
      deletions: 129,
      age: "12m",
      isSelected: true
    ),
    GitHubPullRowValue(
      id: GitHubItem(repository: repo, number: 75),
      number: 75,
      title: "Wire 4-tab navigation and per-place memory",
      author: "Varuas37",
      branchSummary: "ios-v2-ui → ios-v2",
      stateLabel: "Open",
      checksState: .pending,
      additions: 310,
      deletions: 44,
      age: "4m"
    ),
  ]
}

#Preview("GitHub — Dark") {
  GitHubScreen(
    values: GitHubValues(
      repositoryName: "nessalabs/nessa-ios",
      segment: .pulls,
      pulls: GitHubPreviewFixtures.samplePulls
    ),
    actions: GitHubActions()
  )
  .preferredColorScheme(.dark)
}

#Preview("GitHub — Light") {
  GitHubScreen(
    values: GitHubValues(
      repositoryName: "nessalabs/nessa-ios",
      segment: .pulls,
      pulls: GitHubPreviewFixtures.samplePulls
    ),
    actions: GitHubActions()
  )
  .preferredColorScheme(.light)
}
#endif
