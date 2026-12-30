import NessaDesignSystem
import SwiftUI

/// Project folder and file browser using plain monochrome line icons and breadcrumbs.
///
/// Pure drawing view: takes a search query binding, ``FilesValues``, ``FilesActions``, and what
/// a search found, shown in place of the folder while there are words to look for.
struct FilesScreen<Found: View>: View {
  @Environment(\.nessaMetrics) private var metrics

  @Binding var searchQuery: String
  let values: FilesValues
  let actions: FilesActions
  @ViewBuilder let found: Found

  private var searching: Bool {
    !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  var body: some View {
    NessaScreenFrame(
      values.breadcrumbs.last?.name ?? "Files",
      detail: values.branch,
      back: values.currentPath.isEmpty ? nil : actions.navigateUp
    ) {
      VStack(spacing: NessaSpacing.xs) {
        if values.breadcrumbs.count > 1, !searching {
          breadcrumbStrip
        }

        NessaField(
          "Search files and code",
          text: $searchQuery,
          leadingIcon: .search,
          clearAccessibilityLabel: "Clear search"
        )
        .padding(.horizontal, metrics.pageMargin)

        if searching { found } else { contentBody }
      }
      .padding(.top, NessaSpacing.xxs)
    }
  }

  private var breadcrumbStrip: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: NessaSpacing.xxs) {
        ForEach(Array(values.breadcrumbs.enumerated()), id: \.element.id) { index, segment in
          if index > 0 {
            NessaIcon(.chevronRight, size: NessaIconStyle.pathStep)
              .foregroundStyle(NessaColor.quietInk)
              .accessibilityHidden(true)
          }

          let isLast = index == values.breadcrumbs.count - 1
          Button {
            if !isLast {
              actions.openFolder(segment.path)
            }
          } label: {
            Text(segment.name)
              .nessaFont(.age)
              .foregroundStyle(isLast ? NessaColor.ink : NessaColor.quietInk)
              .padding(.horizontal, NessaSpacing.xs)
              .frame(minHeight: metrics.minTapTarget)
              .contentShape(Rectangle())
          }
          .buttonStyle(.nessaPress)
          .disabled(isLast)
        }
      }
      .padding(.horizontal, metrics.pageMargin)
    }
  }

  @ViewBuilder
  private var contentBody: some View {
    if let error = values.error, values.entries.isEmpty {
      NessaEmptyPlace(
        icon: .folder,
        title: "Couldn't read files",
        subtitle: error,
        actionTitle: "Try again",
        action: { Task { await actions.refresh() } }
      )
    } else if values.isLoading && values.entries.isEmpty {
      ProgressView()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    } else if values.entries.isEmpty {
      NessaEmptyPlace(
        icon: .folder,
        title: "Empty folder",
        refresh: actions.refresh
      )
    } else {
      ScrollView {
        LazyVStack(spacing: NessaSpacing.rowGap) {
          ForEach(values.entries) { entry in
            Button {
              if entry.isFolder {
                actions.openFolder(entry.path)
              } else {
                actions.openFile(entry.path)
              }
            } label: {
              NessaListRow(
                title: entry.name,
                detail: entry.detail,
                isSelected: entry.isSelected
              ) {
                NessaIcon(entry.isFolder ? .folder : .file, size: NessaIconStyle.row)
                  .foregroundStyle(NessaColor.quietInk)
              } trailing: {
                HStack(spacing: NessaSpacing.xs) {
                  if let changeLabel = entry.changeLabel {
                    NessaCountLabel(changeLabel, style: .pill)
                  }
                  if entry.isFolder {
                    NessaIcon(.chevronRight, size: NessaIconStyle.chevron)
                      .foregroundStyle(NessaColor.quietInk)
                  }
                }
              }
            }
            .buttonStyle(.nessaPress)
            .disabled(entry.isGone)
          }
          if values.hasMore {
            Group {
              if let error = values.error {
                VStack(spacing: NessaSpacing.xs) {
                  Text(error).nessaFont(.secondLine).foregroundStyle(NessaColor.quietInk)
                  NessaMainButton("Load more", variant: .quiet) {
                    Task { await actions.readMore() }
                  }
                }
              } else {
                ProgressView().task(id: values.entries.count) { await actions.readMore() }
              }
            }
            .frame(maxWidth: .infinity, minHeight: metrics.minTapTarget)
          }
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

// MARK: - Previews

#if DEBUG
private enum FilesPreviewFixtures {
  static let sample = FilesValues(
    branch: "ios-v2-ui",
    currentPath: "Sources/NessaDesignSystem",
    entries: [
      FileEntryRowValue(path: "Sources/NessaDesignSystem/Tokens", name: "Tokens", isFolder: true, changeLabel: "M"),
      FileEntryRowValue(path: "Sources/NessaDesignSystem/Primitives", name: "Primitives", isFolder: true),
      FileEntryRowValue(path: "Sources/NessaDesignSystem/DesignTokens.swift", name: "DesignTokens.swift", isFolder: false, detail: "1.4 KB", changeLabel: "M", isSelected: true),
      FileEntryRowValue(path: "Sources/NessaDesignSystem/NessaIcon.swift", name: "NessaIcon.swift", isFolder: false, detail: "13.1 KB"),
    ]
  )
}

#Preview("Files — Dark") {
  FilesScreen(searchQuery: .constant(""), values: FilesPreviewFixtures.sample, actions: FilesActions()) {}
    .preferredColorScheme(.dark)
}

#Preview("Files — Light") {
  FilesScreen(searchQuery: .constant(""), values: FilesPreviewFixtures.sample, actions: FilesActions()) {}
    .preferredColorScheme(.light)
}
#endif
