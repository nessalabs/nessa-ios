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
    // Every place in view where the row fits, spread over its whole width; otherwise it scrolls.
    ViewThatFits(in: .horizontal) {
      row.frame(maxWidth: .infinity)
      ScrollView(.horizontal, showsIndicators: false) { row }
    }
    .accessibilityElement(children: .contain)
  }

  private var row: some View {
    HStack(spacing: 0) {
      ForEach(items) { tab($0) }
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

  private func tab(_ item: Item) -> some View {
    let isSelected = item.id == selection

    return Button {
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
            .fixedSize()
        }
      }
      .foregroundStyle(isSelected ? NessaColor.ink : NessaColor.quietInk)
      .padding(.horizontal, isSelected ? NessaSpacing.sm : 0)
      .frame(minHeight: metrics.projectTabHeight)
      .background {
        if isSelected {
          Capsule()
            .fill(NessaColor.lit)
            .matchedGeometryEffect(id: "projectTab", in: activePill)
        }
      }
      .frame(
        minWidth: Self.narrowest, maxWidth: isSelected ? nil : .infinity,
        minHeight: metrics.minTapTarget)
      // The chosen place keeps its name's whole width; the others share what is left.
      .fixedSize(horizontal: isSelected, vertical: false)
      .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
    .accessibilityLabel(item.title)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }

  /// Seven places and the chosen one's name fit a phone's width at this one.
  private static var narrowest: CGFloat { 32 }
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
