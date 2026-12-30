import SwiftUI

/// One place icon item rendered in a ``NessaSideIcons`` column.
public struct NessaSideIconItem<Tab: Hashable>: Identifiable {
  public let id: Tab
  public let title: String
  public let icon: NessaIconName

  public init(id: Tab, title: String, icon: NessaIconName) {
    self.id = id
    self.title = title
    self.icon = icon
  }
}

/// Vertical column of project place icons for the Duo's right edge,
/// with an optional bottom slot for utility actions such as Chat details and Expand.
public struct NessaSideIcons<Tab: Hashable, Footer: View>: View {
  public typealias Item = NessaSideIconItem<Tab>

  @Environment(\.nessaMetrics) private var metrics
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private let items: [Item]
  @Binding private var selection: Tab
  private let footer: Footer

  public init(
    items: [Item],
    selection: Binding<Tab>,
    @ViewBuilder footer: () -> Footer
  ) {
    self.items = items
    self._selection = selection
    self.footer = footer()
  }

  public var body: some View {
    let columnWidth = metrics.sideIconSize > 0 ? metrics.sideIconSize : metrics.minTapTarget
    let buttonSize = min(metrics.roundButtonSize, columnWidth)

    VStack(spacing: NessaSpacing.xs) {
      ForEach(items) { item in
        let isSelected = item.id == selection

        NessaIconButton(
          item.icon,
          variant: isSelected ? .selected : .quiet,
          accessibilityLabel: item.title,
          size: buttonSize
        ) {
          withAnimation(reduceMotion ? nil : NessaMotion.morph) {
            selection = item.id
          }
        }
      }

      Spacer(minLength: NessaSpacing.sm)

      if Footer.self != EmptyView.self {
        VStack(spacing: NessaSpacing.xs) {
          footer
        }
      }
    }
    .padding(.vertical, NessaSpacing.xs)
    .frame(width: columnWidth)
    .accessibilityElement(children: .contain)
  }
}

extension NessaSideIcons where Footer == EmptyView {
  public init(items: [Item], selection: Binding<Tab>) {
    self.init(items: items, selection: selection) {
      EmptyView()
    }
  }
}

// MARK: - Previews

private struct NessaSideIconsPreview: View {
  private enum Place: Hashable {
    case chats, files, github, terminal, browser, handoffs
  }

  @State private var selection: Place = .chats
  @State private var isExpanded = false

  private let items: [NessaSideIconItem<Place>] = [
    .init(id: .chats, title: "Chats", icon: .chats),
    .init(id: .files, title: "Files", icon: .file),
    .init(id: .github, title: "GitHub", icon: .pull),
    .init(id: .terminal, title: "Terminal", icon: .terminal),
    .init(id: .browser, title: "Browser", icon: .site),
    .init(id: .handoffs, title: "Handoffs", icon: .handoff),
  ]

  var body: some View {
    HStack {
      Spacer()
      NessaSideIcons(items: items, selection: $selection) {
        NessaIconButton(.details, variant: .quiet, accessibilityLabel: "Chat details") {}
        NessaIconButton(
          .split,
          variant: isExpanded ? .selected : .quiet,
          accessibilityLabel: isExpanded ? "Collapse detail" : "Expand detail"
        ) {
          isExpanded.toggle()
        }
      }
    }
    .frame(height: 460)
    .padding(NessaSpacing.sm)
    .background(NessaColor.ground)
    .environment(\.nessaMetrics, .duo)
  }
}

#Preview("SideIcons — Dark (Duo)") {
  NessaSideIconsPreview()
    .preferredColorScheme(.dark)
}

#Preview("SideIcons — Light (Duo)") {
  NessaSideIconsPreview()
    .preferredColorScheme(.light)
}

#Preview("SideIcons — Accessibility XXL") {
  NessaSideIconsPreview()
    .environment(\.dynamicTypeSize, .accessibility3)
    .preferredColorScheme(.dark)
}
