import NessaDesignSystem
import SwiftUI

/// Sheet or panel displaying a chat's environment, agent configuration, and produced artifacts.
struct ChatDetailsPanel: View {
  let details: ChatDetailsValue
  let onOpenChanges: (() -> Void)?
  let onSelectArtifact: (String) -> Void
  let onClose: () -> Void

  var body: some View {
    NessaSheetFrame(
      title: details.title,
      onClose: onClose
    ) {
      ScrollView {
        VStack(alignment: .leading, spacing: NessaSpacing.lg) {
          if !details.environmentProperties.isEmpty {
            VStack(alignment: .leading, spacing: NessaSpacing.xs) {
              NessaGroupTitle("Environment")
              NessaPropertyList(items: details.environmentProperties) { item in
                if item.id == "changes" {
                  onOpenChanges?()
                }
              }
            }
          }

          if !details.agentProperties.isEmpty {
            VStack(alignment: .leading, spacing: NessaSpacing.xs) {
              NessaGroupTitle("Agent")
              NessaPropertyList(items: details.agentProperties)
            }
          }

          if !details.artifacts.isEmpty {
            NessaFoldingGroup(title: "Outputs", items: details.artifacts, initialLimit: 5) { artifact in
              Button {
                onSelectArtifact(artifact.id)
              } label: {
                NessaListRow(title: artifact.title, detail: artifact.subtitle) {
                  NessaIcon(.artifact, size: 18)
                    .foregroundStyle(NessaColor.quietInk)
                } trailing: {
                  NessaIcon(.chevronRight, size: 16)
                    .foregroundStyle(NessaColor.quietInk)
                }
              }
              .buttonStyle(.plain)
            }
          }
        }
        .padding(NessaSpacing.md)
      }
    }
  }
}
