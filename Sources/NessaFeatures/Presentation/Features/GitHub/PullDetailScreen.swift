import NessaDesignSystem
import SwiftUI

/// Pull request detail screen showing checks, approvals, changed files, and a
/// confirmation-gated Merge button. Has no `.preferredColorScheme(.dark)` override.
///
/// Renders `NessaEmptyPlace` when `values` is `nil` (on Duo before a PR is selected).
struct PullDetailScreen: View {
  @Environment(\.nessaMetrics) private var metrics

  let values: PullDetailValues?
  let actions: PullDetailActions

  @State private var confirmation = PullMergeConfirmationState(canMerge: false)

  var body: some View {
    if let values {
      NessaScreenFrame(
        "#\(values.number) \(values.title)",
        detail: "\(values.branch) → \(values.base)",
        back: actions.back
      ) {
        ScrollView {
          VStack(alignment: .leading, spacing: metrics.groupGap) {
            NessaPropertyList(items: metadataItems(for: values))

            if !values.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
              NessaCard {
                Text(values.body)
                  .nessaFont(.text)
                  .foregroundStyle(NessaColor.ink)
                  .fixedSize(horizontal: false, vertical: true)
              }
            }

            if !values.checks.isEmpty {
              VStack(alignment: .leading, spacing: NessaSpacing.xs) {
                NessaGroupTitle("Checks", count: values.checks.count)
                NessaCard(padding: NessaSpacing.sm) {
                  VStack(spacing: NessaSpacing.xs) {
                    ForEach(values.checks) { check in
                      HStack(spacing: NessaSpacing.sm) {
                        checkBadge(check.state)
                        VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
                          Text(check.name)
                            .nessaFont(.text)
                            .foregroundStyle(NessaColor.ink)
                          if !check.detail.isEmpty {
                            Text(check.detail)
                              .nessaFont(.secondLine)
                              .foregroundStyle(NessaColor.quietInk)
                          }
                        }
                        Spacer(minLength: 0)
                      }
                    }
                  }
                }
              }
            }

            if !values.reviews.isEmpty {
              VStack(alignment: .leading, spacing: NessaSpacing.xs) {
                NessaGroupTitle("Approvals", count: values.reviews.count)
                NessaCard(padding: NessaSpacing.sm) {
                  VStack(spacing: NessaSpacing.xs) {
                    ForEach(values.reviews) { review in
                      HStack(spacing: NessaSpacing.sm) {
                        Text(review.author)
                          .nessaFont(.textSemibold)
                          .foregroundStyle(NessaColor.ink)
                        Spacer(minLength: 0)
                        NessaCountLabel(verdictLabel(review.verdict), style: .pill)
                      }
                    }
                  }
                }
              }
            }

            if !values.files.isEmpty {
              VStack(alignment: .leading, spacing: NessaSpacing.xs) {
                NessaGroupTitle("Changed files", count: values.files.count)
                VStack(spacing: NessaSpacing.rowGap) {
                  ForEach(values.files) { file in
                    Button {
                      actions.openFile(file.path)
                    } label: {
                      NessaListRow(title: file.path) {
                        NessaIcon(.file, size: 18)
                          .foregroundStyle(NessaColor.quietInk)
                      } trailing: {
                        HStack(spacing: NessaSpacing.xxs) {
                          if file.additions > 0 {
                            Text("+\(file.additions)")
                              .nessaFont(.count)
                              .foregroundStyle(NessaColor.added)
                          }
                          if file.deletions > 0 {
                            Text("-\(file.deletions)")
                              .nessaFont(.count)
                              .foregroundStyle(NessaColor.removed)
                          }
                        }
                      }
                    }
                    .buttonStyle(.nessaPress)
                  }
                }
              }
            }

            if let error = values.error {
              NessaCard {
                Text(error)
                  .nessaFont(.secondLine)
                  .foregroundStyle(NessaColor.destructive)
              }
            }
          }
          .padding(.horizontal, metrics.detailMargin)
          .padding(.top, NessaSpacing.xs)
          .padding(.bottom, NessaSpacing.xl)
        }
      } foot: {
        if values.canMerge {
          VStack(spacing: NessaSpacing.xs) {
            NessaMainButton(
              values.isMerging ? "Merging…" : "Merge pull request",
              variant: .primary
            ) {
              confirmation = PullMergeConfirmationState(
                canMerge: values.canMerge,
                selectedMethod: values.methods.first ?? .squash
              )
              confirmation.requestMerge()
            }
            .disabled(values.isMerging)
          }
          .padding(.horizontal, metrics.detailMargin)
          .padding(.vertical, NessaSpacing.sm)
          .background(NessaColor.ground)
        }
      }
      .alert(
        "Merge pull request #\(values.number)?",
        isPresented: Binding(
          get: { confirmation.isConfirming },
          set: { if !$0 { confirmation.cancelMerge() } }
        )
      ) {
        Button("Merge (\(confirmation.selectedMethod.rawValue))") {
          if let method = confirmation.confirmMerge() {
            actions.merge(method)
          }
        }
        Button("Cancel", role: .cancel) {
          confirmation.cancelMerge()
        }
      } message: {
        Text("This merges \(values.branch) into \(values.base).")
      }
    } else {
      NessaEmptyPlace(
        icon: .pull,
        title: "Open a pull request or issue",
        subtitle: "Select an item from the repository list to inspect it."
      )
      .background(NessaColor.ground)
    }
  }

  private func metadataItems(for values: PullDetailValues) -> [NessaPropertyItem] {
    [
      NessaPropertyItem(id: "state", label: "Status", value: values.stateLabel),
      NessaPropertyItem(id: "author", label: "Author", value: values.author),
      NessaPropertyItem(id: "mergeable", label: "Merge", value: values.mergeableLabel),
      NessaPropertyItem(
        id: "diff",
        label: "Changes",
        value: "+\(values.additions) / -\(values.deletions)"
      ),
    ]
  }

  private func checkBadge(_ state: GitHubCheck.State) -> some View {
    let icon: NessaIconName = switch state {
    case .pass: .check
    case .fail: .close
    case .pending: .wave
    }
    let color: Color = switch state {
    case .pass: NessaColor.added
    case .fail: NessaColor.removed
    case .pending: NessaColor.warning
    }
    return NessaIcon(icon, size: 16)
      .foregroundStyle(color)
      .accessibilityLabel(state.rawValue)
  }

  private func verdictLabel(_ verdict: GitHubReview.Verdict) -> String {
    switch verdict {
    case .approved: "Approved"
    case .changes: "Changes requested"
    case .commented: "Commented"
    }
  }
}

// MARK: - Previews

#if DEBUG
private enum PullDetailPreviewFixtures {
  static let repo = GitHubRepository("nessalabs/nessa-ios")!
  static let sample = PullDetailValues(
    item: GitHubItem(repository: repo, number: 74),
    number: 74,
    title: "Rebuild design tokens and layout shells",
    author: "Varuas37",
    branch: "ios-v2",
    base: "main",
    stateLabel: "Open",
    body: "Unifies semantic tokens, primitives, composites, and adaptive Duo shells.",
    additions: 842,
    deletions: 129,
    checks: [
      PullCheckRowValue(id: "ci", name: "swift test", state: .pass, detail: "Passed in 24s"),
      PullCheckRowValue(id: "arch", name: "verify_architecture", state: .pass, detail: "Clean"),
    ],
    reviews: [
      PullReviewRowValue(id: "r1", author: "verifier", verdict: .approved, body: "Looks great!")
    ],
    files: [
      PullChangedFileRowValue(path: "Sources/NessaDesignSystem/Tokens/Colors.swift", additions: 178, deletions: 0),
      PullChangedFileRowValue(path: "Sources/NessaDesignSystem/DesignTokens.swift", additions: 12, deletions: 100),
    ],
    canMerge: true,
    mergeableLabel: "Ready to merge",
    methods: [.squash, .merge]
  )
}

#Preview("PullDetail — Dark") {
  PullDetailScreen(values: PullDetailPreviewFixtures.sample, actions: PullDetailActions(back: {}))
    .preferredColorScheme(.dark)
}

#Preview("PullDetail — Light") {
  PullDetailScreen(values: PullDetailPreviewFixtures.sample, actions: PullDetailActions(back: {}))
    .preferredColorScheme(.light)
}

#Preview("PullDetail — Empty Duo") {
  PullDetailScreen(values: nil, actions: PullDetailActions())
    .preferredColorScheme(.dark)
}
#endif
