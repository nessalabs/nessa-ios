import NessaDesignSystem
import SwiftUI

/// Pure presentational screen for reviewing changed files and the agent's change guide.
///
/// Named `NessaChangesScreen` while legacy `Work/Changes/ChangesScreen` remains in the
/// module until Step 10 cleanup.
public struct NessaChangesScreen: View {
  @Environment(\.nessaMetrics) private var metrics
  @Environment(\.nessaScreenPlacement) private var placement

  private let values: ChangesScreenValues
  @Binding private var selectedTab: ChangesTab
  private let selectedFileCode: Binding<CodeDocument>?
  private let onBack: (() -> Void)?
  private let onSelectFile: (String) -> Void
  private let onToggleReviewed: (String) -> Void
  private let onRefresh: () -> Void

  public init(
    values: ChangesScreenValues,
    selectedTab: Binding<ChangesTab>,
    selectedFileCode: Binding<CodeDocument>? = nil,
    onBack: (() -> Void)? = nil,
    onSelectFile: @escaping (String) -> Void = { _ in },
    onToggleReviewed: @escaping (String) -> Void = { _ in },
    onRefresh: @escaping () -> Void = {}
  ) {
    self.values = values
    self._selectedTab = selectedTab
    self.selectedFileCode = selectedFileCode
    self.onBack = onBack
    self.onSelectFile = onSelectFile
    self.onToggleReviewed = onToggleReviewed
    self.onRefresh = onRefresh
  }

  public var body: some View {
    NessaScreenFrame(
      values.title,
      detail: values.comparedLabel ?? (values.files.isEmpty ? nil : values.progressSummary),
      back: onBack
    ) {
      NessaIconButton(.reload, variant: .quiet, accessibilityLabel: "Refresh changes", action: onRefresh)
    } content: {
      if let errorMessage = values.errorMessage {
        NessaEmptyPlace(
          icon: .diff,
          title: "Couldn't read changes",
          subtitle: errorMessage,
          actionTitle: "Try again",
          action: onRefresh
        )
      } else if values.files.isEmpty && !values.isLoading {
        NessaEmptyPlace(
          icon: .diff,
          title: "No changed files",
          subtitle: "Changes made by the agent will appear here.",
          actionTitle: "Refresh",
          action: onRefresh
        )
      } else {
        ScrollView {
          VStack(alignment: .leading, spacing: NessaSpacing.md) {
            summaryHeader

            switch selectedTab {
            case .files:
              filesSection
            case .guide:
              guideSection
            }
          }
          .padding(.horizontal, horizontalMargin)
          .padding(.vertical, NessaSpacing.md)
        }
      }
    }
  }

  private var horizontalMargin: CGFloat {
    placement == .detail ? metrics.detailMargin : metrics.pageMargin
  }

  private var summaryHeader: some View {
    HStack(alignment: .center, spacing: NessaSpacing.sm) {
      if !values.guideSteps.isEmpty {
        NessaSegments(options: ChangesTab.allCases, selection: $selectedTab) { $0.rawValue }
      }

      Spacer(minLength: NessaSpacing.xs)

      HStack(spacing: NessaSpacing.xs) {
        NessaCountLabel(values.progressSummary)
        Text("+\(values.totalAdditions)")
          .nessaFont(.count)
          .monospacedDigit()
          .foregroundStyle(NessaColor.added)
        Text("-\(values.totalDeletions)")
          .nessaFont(.count)
          .monospacedDigit()
          .foregroundStyle(NessaColor.removed)
      }
    }
  }

  private var filesSection: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.md) {
      NessaCard(padding: NessaSpacing.xs) {
        VStack(spacing: NessaSpacing.xxs) {
          ForEach(values.files) { file in
            let isSelected = values.selectedFilePath == file.path

            VStack(spacing: 0) {
              Button {
                onSelectFile(file.path)
              } label: {
                NessaListRow(
                  title: file.fileName,
                  detail: file.folder.isEmpty ? nil : file.folder,
                  isSelected: isSelected
                ) {
                  NessaIcon(.file, size: 18)
                    .foregroundStyle(NessaColor.quietInk)
                } trailing: {
                  HStack(spacing: NessaSpacing.xs) {
                    if !file.isBinary {
                      Text("+\(file.additions)")
                        .nessaFont(.count)
                        .monospacedDigit()
                        .foregroundStyle(NessaColor.added)
                      Text("-\(file.deletions)")
                        .nessaFont(.count)
                        .monospacedDigit()
                        .foregroundStyle(NessaColor.removed)
                    } else {
                      NessaCountLabel("Binary")
                    }

                    NessaIconButton(
                      .check,
                      variant: file.isReviewed ? .selected : .quiet,
                      accessibilityLabel: file.isReviewed ? "Mark \(file.fileName) unreviewed" : "Mark \(file.fileName) reviewed",
                      size: 30
                    ) {
                      onToggleReviewed(file.path)
                    }
                  }
                }
              }
              .buttonStyle(.plain)

              if isSelected, let selectedFileCode {
                inlineDiffView(code: selectedFileCode)
              }
            }
          }
        }
      }
    }
  }

  private func inlineDiffView(code: Binding<CodeDocument>) -> some View {
    // Sideways scrolling stays inside the file's diff card, never the enclosing page.
    ScrollView(.horizontal, showsIndicators: true) {
      CodeLinesView(code)
        .frame(minHeight: 160, maxHeight: 420)
    }
    .padding(.top, NessaSpacing.xs)
    .padding(.horizontal, NessaSpacing.xs)
    .background(
      NessaColor.ground,
      in: RoundedRectangle(cornerRadius: NessaRadius.control, style: .continuous)
    )
  }

  private var guideSection: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      if values.guideSteps.isEmpty {
        NessaEmptyPlace(
          icon: .layers,
          title: "No guide available",
          subtitle: "Switch to Files to inspect each changed file directly."
        )
      } else {
        ForEach(values.guideSteps) { step in
          NessaCard {
            VStack(alignment: .leading, spacing: NessaSpacing.xs) {
              Text(step.title)
                .nessaFont(.textSemibold)
                .foregroundStyle(NessaColor.ink)
              Text(step.explanation)
                .nessaFont(.secondLine)
                .foregroundStyle(NessaColor.quietInk)

              if !step.filePaths.isEmpty {
                VStack(spacing: NessaSpacing.xxs) {
                  ForEach(step.filePaths, id: \.self) { path in
                    Button {
                      selectedTab = .files
                      onSelectFile(path)
                    } label: {
                      NessaListRow(title: path) {
                        NessaIcon(.file, size: 16)
                          .foregroundStyle(NessaColor.quietInk)
                      } trailing: {
                        NessaIcon(.chevronRight, size: 14)
                          .foregroundStyle(NessaColor.quietInk)
                      }
                    }
                    .buttonStyle(.plain)
                  }
                }
                .padding(.top, NessaSpacing.xs)
              }
            }
          }
        }
      }
    }
  }
}

// MARK: - Previews

private struct NessaChangesScreenPreview: View {
  @State private var tab: ChangesTab = .files
  @State private var selectedPath: String? = "Sources/NessaDesignSystem/Primitives/NessaCard.swift"

  private var values: ChangesScreenValues {
    ChangesScreenValues(
      title: "Changes",
      comparedLabel: "ios-v2-ui vs main",
      files: [
        .init(path: "Sources/NessaDesignSystem/Primitives/NessaCard.swift", additions: 99, deletions: 0, isReviewed: true),
        .init(path: "Sources/NessaDesignSystem/Primitives/NessaListRow.swift", additions: 214, deletions: 12, isReviewed: false),
        .init(path: "Sources/NessaDesignSystem/Composites/NessaMessageBox.swift", additions: 217, deletions: 4, isReviewed: false),
      ],
      guideSteps: [
        .init(
          id: 1,
          title: "Core surface primitives",
          explanation: "Start with NessaCard and NessaListRow, which define the shared row and surface metrics.",
          filePaths: [
            "Sources/NessaDesignSystem/Primitives/NessaCard.swift",
            "Sources/NessaDesignSystem/Primitives/NessaListRow.swift",
          ]
        ),
      ],
      selectedFilePath: selectedPath
    )
  }

  var body: some View {
    NessaChangesScreen(
      values: values,
      selectedTab: $tab,
      onBack: {},
      onSelectFile: { path in
        selectedPath = selectedPath == path ? nil : path
      }
    )
  }
}

#Preview("Changes — Dark") {
  NessaChangesScreenPreview()
    .preferredColorScheme(.dark)
}

#Preview("Changes — Light") {
  NessaChangesScreenPreview()
    .preferredColorScheme(.light)
}
