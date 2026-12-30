import SwiftUI

/// Horizontal scrolling icon tabs for a project's places where the active tab
/// expands to show both its icon and its title.
public struct NessaProjectTabs<Tab: Hashable>: View {
  public struct Item: Identifiable {
    public let id: Tab
    public let title: String
    public let icon: NessaIconName

    public init(id: Tab, title: String, icon: NessaIconName) {
      self.id = id
      self.title = title
      self.icon = icon
    }
  }

  @Environment(\.nessaMetrics) private var metrics
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Namespace private var activePill

  private let items: [Item]
  @Binding private var selection: Tab

  public init(items: [Item], selection: Binding<Tab>) {
    self.items = items
    self._selection = selection
  }

  public var body: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: NessaSpacing.xxs) {
        ForEach(items) { item in
          let isSelected = item.id == selection

          Button {
            withAnimation(reduceMotion ? nil : NessaMotion.morph) {
              selection = item.id
            }
          } label: {
            HStack(spacing: NessaSpacing.xs) {
              NessaIcon(item.icon, size: 18)
              if isSelected {
                Text(item.title)
                  .nessaFont(.secondLine)
                  .lineLimit(1)
              }
            }
            .foregroundStyle(isSelected ? NessaColor.ink : NessaColor.quietInk)
            .padding(.horizontal, isSelected ? NessaSpacing.sm : NessaSpacing.xs)
            .frame(minWidth: metrics.projectTabHeight, minHeight: metrics.projectTabHeight)
            .background {
              if isSelected {
                Capsule()
                  .fill(NessaColor.lit)
                  .matchedGeometryEffect(id: "projectTab", in: activePill)
              }
            }
            .frame(minWidth: metrics.minTapTarget, minHeight: metrics.minTapTarget)
            .contentShape(Rectangle())
          }
          .buttonStyle(.nessaPress)
          .accessibilityLabel(item.title)
          .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
      }
      .padding(.horizontal, 3)
      .background {
        if dynamicTypeSize.isAccessibilitySize {
          Capsule()
            .fill(NessaColor.surface)
        } else {
          Capsule()
            .fill(NessaColor.surface)
            .frame(height: metrics.projectTabStripHeight)
        }
      }
    }
    .accessibilityElement(children: .contain)
  }
}

// MARK: - Previews

private struct NessaProjectTabsPreview: View {
  private enum Place: Hashable {
    case coordinator, chats, files, github, terminal, browser, handoffs
  }

  @State private var selection: Place = .coordinator

  private var items: [NessaProjectTabs<Place>.Item] {
    [
      .init(id: .coordinator, title: "Coordinator", icon: .agents),
      .init(id: .chats, title: "Chats", icon: .chats),
      .init(id: .files, title: "Files", icon: .file),
      .init(id: .github, title: "GitHub", icon: .pull),
      .init(id: .terminal, title: "Terminal", icon: .terminal),
      .init(id: .browser, title: "Browser", icon: .site),
      .init(id: .handoffs, title: "Handoffs", icon: .handoff),
    ]
  }

  var body: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.md) {
      NessaProjectTabs(items: items, selection: $selection)
      NessaProjectTabs(items: [], selection: $selection)
    }
    .padding(NessaSpacing.md)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(NessaColor.ground)
  }
}

#Preview("ProjectTabs — Dark") {
  NessaProjectTabsPreview()
    .preferredColorScheme(.dark)
}

#Preview("ProjectTabs — Light") {
  NessaProjectTabsPreview()
    .preferredColorScheme(.light)
}

#Preview("ProjectTabs — Accessibility XXL") {
  NessaProjectTabsPreview()
    .environment(\.dynamicTypeSize, .accessibility3)
    .preferredColorScheme(.dark)
}
