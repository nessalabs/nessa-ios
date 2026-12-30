import NessaDesignSystem
import SwiftUI

/// Actions emitted by ``ArtifactDetailScreen`` to its coordinator.
struct ArtifactDetailActions {
  let back: (() -> Void)?
  let toggleExpand: () -> Void
  let openChat: ((String) -> Void)?
  let share: (() -> Void)?
}

/// Pure drawing detail screen for one artifact, supporting an expanded full-window preview mode
/// and a compact metadata `NessaPropertyList`.
struct ArtifactDetailScreen<PreviewContent: View>: View {
  @Environment(\.nessaMetrics) private var metrics

  let detail: ArtifactDetailValue
  let actions: ArtifactDetailActions
  @ViewBuilder let previewContent: PreviewContent

  var body: some View {
    NessaScreenFrame(
      detail.tile.title,
      detail: detail.subtitle,
      back: actions.back
    ) {
      HStack(spacing: NessaSpacing.xs) {
        NessaIconButton(
          .split,
          variant: detail.isExpanded ? .selected : .quiet,
          accessibilityLabel: detail.isExpanded ? "Collapse artifact" : "Expand artifact",
          action: actions.toggleExpand
        )

        if let chatID = detail.tile.chatID, let openChat = actions.openChat {
          NessaIconButton(
            .chat,
            variant: .quiet,
            accessibilityLabel: "Open chat"
          ) {
            openChat(chatID)
          }
        }

        if let share = actions.share {
          NessaIconButton(
            .link,
            variant: .quiet,
            accessibilityLabel: "Share artifact",
            action: share
          )
        }
      }
    } content: {
      if detail.isExpanded {
        previewContent
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        ScrollView {
          VStack(alignment: .leading, spacing: metrics.groupGap) {
            NessaCard(padding: 0) {
              previewContent
                .frame(maxWidth: .infinity, minHeight: 240)
            }

            NessaPropertyList(items: propertyItems)
          }
          .padding(.horizontal, metrics.pageMargin)
          .padding(.top, NessaSpacing.sm)
          .padding(.bottom, NessaSpacing.xl)
        }
      }
    }
  }

  private var propertyItems: [NessaPropertyItem] {
    [
      NessaPropertyItem(id: "project", label: "Project", value: detail.tile.projectName),
      NessaPropertyItem(id: "kind", label: "Type", value: detail.tile.kindLabel),
      NessaPropertyItem(id: "file", label: "File", value: detail.tile.name),
      NessaPropertyItem(id: "size", label: "Size", value: detail.tile.sizeLabel),
      NessaPropertyItem(
        id: "version",
        label: "Version",
        value: detail.versionCount > 1
          ? "\(detail.tile.version) of \(detail.versionCount)"
          : "\(detail.tile.version)"
      ),
      NessaPropertyItem(id: "updated", label: "Updated", value: detail.tile.age),
    ]
  }
}

// MARK: - Previews

private struct ArtifactDetailScreenPreview: View {
  @State private var expanded = false

  private var detail: ArtifactDetailValue {
    let gw = GatewayID(rawValue: "gw-1")!
    let tile = ArtifactTileValue(
      id: GatewayItemID(gateway: gw, raw: "a-1"),
      artifactID: "a-1",
      gateway: gw,
      title: "Architecture Audit Report",
      name: "audit.md",
      kind: .document,
      projectID: "ios",
      projectName: "nessa-ios",
      age: "5m",
      recordedAtMs: 1_700_000_300_000,
      chatID: "c-1",
      version: 2,
      digest: "sha256:1",
      sizeLabel: "14.2 KB",
      isSelected: true
    )
    return ArtifactDetailValue(
      tile: tile,
      mediaType: "text/markdown",
      versionCount: 2,
      isExpanded: expanded
    )
  }

  var body: some View {
    ArtifactDetailScreen(
      detail: detail,
      actions: ArtifactDetailActions(
        back: {},
        toggleExpand: { expanded.toggle() },
        openChat: { _ in },
        share: {}
      )
    ) {
      NessaEmptyPlace(
        icon: .file,
        title: "audit.md",
        subtitle: "Preview content renders here."
      )
    }
  }
}

#Preview("ArtifactDetailScreen — Dark") {
  ArtifactDetailScreenPreview()
    .preferredColorScheme(.dark)
}

#Preview("ArtifactDetailScreen — Light") {
  ArtifactDetailScreenPreview()
    .preferredColorScheme(.light)
}
