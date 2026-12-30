import SwiftUI

/// Bottom navigation bar for narrow phone screens: four labeled tabs inside a
/// neutral capsule strip beside a round New button.
public struct NessaBottomBar<Tab: Hashable>: View {
  public struct Item: Identifiable {
    public let id: Tab
    public let title: String
    public let icon: NessaIconName
    public let badgeCount: Int

    public init(
      id: Tab,
      title: String,
      icon: NessaIconName,
      badgeCount: Int = 0
    ) {
      self.id = id
      self.title = title
      self.icon = icon
      self.badgeCount = badgeCount
    }
  }

  @Environment(\.nessaMetrics) private var metrics
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Namespace private var activeTabIndicator

  private let items: [Item]
  @Binding private var selection: Tab
  private let newIcon: NessaIconName
  private let newAccessibilityLabel: String
  private let onNew: () -> Void

  public init(
    items: [Item],
    selection: Binding<Tab>,
    newIcon: NessaIconName = .compose,
    newAccessibilityLabel: String = "New chat",
    onNew: @escaping () -> Void
  ) {
    self.items = items
    self._selection = selection
    self.newIcon = newIcon
    self.newAccessibilityLabel = newAccessibilityLabel
    self.onNew = onNew
  }

  public var body: some View {
    let barHeight = metrics.bottomBarHeight > 0 ? metrics.bottomBarHeight : NessaMetrics.phone.bottomBarHeight
    let newSize = metrics.newButtonSize > 0 ? metrics.newButtonSize : NessaMetrics.phone.newButtonSize

    HStack(spacing: NessaSpacing.sm) {
      HStack(spacing: NessaSpacing.xxs) {
        ForEach(items) { item in
          let isSelected = item.id == selection

          Button {
            withAnimation(reduceMotion ? nil : NessaMotion.morph) {
              selection = item.id
            }
          } label: {
            VStack(spacing: 2) {
              NessaIcon(item.icon, size: NessaIconStyle.row)
                // Starts at the icon's corner and grows away from it.
                .overlay(alignment: .topLeading) {
                  if item.badgeCount > 0 {
                    Text("\(item.badgeCount)")
                      .font(.system(size: 10, weight: .semibold))
                      .monospacedDigit()
                      .foregroundStyle(NessaColor.ground)
                      .padding(.horizontal, 3)
                      .frame(minWidth: 16, minHeight: 16)
                      .background(NessaColor.ink, in: Capsule())
                      .fixedSize()
                      .offset(x: NessaIconStyle.row - 2, y: -2)
                  }
                }

              Text(item.title)
                .nessaFont(.age)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
            .foregroundStyle(isSelected ? NessaColor.ink : NessaColor.quietInk)
            .padding(.horizontal, NessaSpacing.xs)
            .frame(maxWidth: .infinity, minHeight: max(barHeight - 8, metrics.minTapTarget))
            .background {
              if isSelected {
                Capsule()
                  .fill(NessaColor.lit)
                  .matchedGeometryEffect(id: "activeTab", in: activeTabIndicator)
              }
            }
            .contentShape(Capsule())
          }
          .buttonStyle(.plain)
          .accessibilityLabel(item.badgeCount > 0 ? "\(item.title), \(item.badgeCount)" : item.title)
          .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
      }
      .padding(NessaSpacing.xxs)
      .frame(minHeight: barHeight)
      .background(NessaColor.surface, in: Capsule())

      NessaIconButton(
        newIcon,
        variant: .filled,
        accessibilityLabel: newAccessibilityLabel,
        size: newSize,
        action: onNew
      )
    }
    .accessibilityElement(children: .contain)
  }
}

// MARK: - Previews

private struct NessaBottomBarPreview: View {
  private enum DemoTab: Hashable {
    case today, projects, tasks, artifacts
  }

  @State private var selection: DemoTab = .today

  private var items: [NessaBottomBar<DemoTab>.Item] {
    [
      .init(id: .today, title: "Today", icon: .today, badgeCount: 2),
      .init(id: .projects, title: "Projects", icon: .folder),
      .init(id: .tasks, title: "Tasks", icon: .tasks),
      .init(id: .artifacts, title: "Artifacts", icon: .artifact),
    ]
  }

  var body: some View {
    VStack {
      Spacer()
      NessaBottomBar(items: items, selection: $selection) {}
        .padding(.horizontal, NessaSpacing.pageMargin)
        .padding(.bottom, NessaSpacing.md)
    }
    .background(NessaColor.ground)
  }
}

#Preview("BottomBar — Dark") {
  NessaBottomBarPreview()
    .preferredColorScheme(.dark)
}

#Preview("BottomBar — Light") {
  NessaBottomBarPreview()
    .preferredColorScheme(.light)
}

#Preview("BottomBar — Accessibility XXL") {
  NessaBottomBarPreview()
    .environment(\.dynamicTypeSize, .accessibility3)
    .preferredColorScheme(.dark)
}
