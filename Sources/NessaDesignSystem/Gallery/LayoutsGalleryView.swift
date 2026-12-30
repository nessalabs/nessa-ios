#if DEBUG
import SwiftUI

/// Debug-only gallery showing `NessaScreenFrame` and all three layout shells
/// with colored placeholder blocks in every slot.
public struct LayoutsGalleryView: View {
  private enum Demo: String, CaseIterable, Identifiable {
    case phone = "Phone"
    case landscape = "Duo"
    case upright = "Upright"
    case expanded = "Expanded"
    case closedDuo = "Closed Duo"

    var id: String { rawValue }
  }

  @State private var demo: Demo = .phone
  @State private var sidebarShown = true
  @State private var drawerOpen = false
  @State private var showsBar = true

  public init() {}

  public var body: some View {
    VStack(spacing: 0) {
      VStack(spacing: NessaSpacing.xs) {
        Picker("Shell", selection: $demo) {
          ForEach(Demo.allCases) { item in
            Text(item.rawValue).tag(item)
          }
        }
        .pickerStyle(.segmented)
        .accessibilityLabel("Layout shell preview")

        controlsBar
      }
      .padding(NessaSpacing.md)
      .background(NessaColor.surface)

      Rectangle()
        .fill(NessaColor.hairline)
        .frame(height: 1)

      previewStage
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .background(NessaColor.ground)
    .navigationTitle("Layouts")
  }

  @ViewBuilder
  private var controlsBar: some View {
    HStack(spacing: NessaSpacing.md) {
      switch demo {
      case .phone, .closedDuo:
        Toggle("Show bar", isOn: $showsBar)
          .nessaFont(.secondLine)
          .tint(NessaColor.accent)
      case .landscape:
        Toggle("Sidebar", isOn: $sidebarShown)
          .nessaFont(.secondLine)
          .tint(NessaColor.accent)
      case .upright:
        Toggle("Drawer open", isOn: $drawerOpen)
          .nessaFont(.secondLine)
          .tint(NessaColor.accent)
      case .expanded:
        Text("Detail spans full width; side icons remain accessible.")
          .nessaFont(.age)
          .foregroundStyle(NessaColor.quietInk)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
  }

  @ViewBuilder
  private var previewStage: some View {
    switch demo {
    case .phone:
      NessaPhoneShell(showsBottomBar: showsBar) {
        NessaScreenFrame("Today", isTabTitle: true) {
          NessaIconButton(.search, variant: .filled, accessibilityLabel: "Search") {}
        } content: {
          SlotBlock(title: "Content", subtitle: "Phone (.alone)", tint: NessaColor.accent)
            .padding(NessaSpacing.md)
        }
      } bottomBar: {
        SlotBlock(title: "BottomBar (56 pt)", subtitle: nil, tint: NessaColor.added)
          .frame(height: NessaMetrics.phone.bottomBarHeight)
      }

    case .landscape:
      NessaWorkspaceShell(
        width: 1024,
        upright: false,
        sidebarShown: sidebarShown,
        sidebarDrawerOpen: .constant(false),
        listShown: true,
        detailExpanded: false
      ) {
        SlotBlock(title: "Sidebar", subtitle: "220 pt", tint: NessaColor.accent)
      } list: {
        NessaScreenFrame("Projects", detail: sidebarShown ? "304 pt" : "340 pt") {
          SlotBlock(title: "List", subtitle: ".list", tint: NessaColor.added)
            .padding(NessaSpacing.sm)
        }
      } detail: {
        NessaScreenFrame("Detail", detail: "Remaining width") {
          SlotBlock(title: "Detail", subtitle: ".detail", tint: NessaColor.warning)
            .padding(NessaSpacing.sm)
        }
      } sideIcons: {
        SlotBlock(title: "Icons", subtitle: "44 pt", tint: NessaColor.removed)
      }

    case .upright:
      NessaWorkspaceShell(
        width: 768,
        upright: true,
        sidebarShown: false,
        sidebarDrawerOpen: $drawerOpen,
        listShown: true,
        detailExpanded: false
      ) {
        SlotBlock(title: "Drawer Sidebar", subtitle: "300 pt", tint: NessaColor.accent)
      } list: {
        NessaScreenFrame("List", detail: "300 pt") {
          SlotBlock(title: "List", subtitle: "Upright", tint: NessaColor.added)
            .padding(NessaSpacing.sm)
        }
      } detail: {
        NessaScreenFrame("Detail", detail: "Upright") {
          SlotBlock(title: "Detail", subtitle: ".detail", tint: NessaColor.warning)
            .padding(NessaSpacing.sm)
        }
      } sideIcons: {
        SlotBlock(title: "Icons", subtitle: "44 pt", tint: NessaColor.removed)
      }

    case .expanded:
      NessaWorkspaceShell(
        width: 1024,
        upright: false,
        sidebarShown: true,
        sidebarDrawerOpen: .constant(false),
        listShown: true,
        detailExpanded: true
      ) {
        SlotBlock(title: "Sidebar", subtitle: "Hidden", tint: NessaColor.accent)
      } list: {
        SlotBlock(title: "List", subtitle: "Hidden", tint: NessaColor.added)
      } detail: {
        NessaScreenFrame("Expanded Detail", detail: "Full width") {
          SlotBlock(title: "Expanded Detail", subtitle: "Covers sidebar + list", tint: NessaColor.warning)
            .padding(NessaSpacing.sm)
        }
      } sideIcons: {
        SlotBlock(title: "Icons", subtitle: "Collapse", tint: NessaColor.removed)
      }

    case .closedDuo:
      NessaClosedDuoShell(showsSideBar: showsBar) {
        NessaScreenFrame("Today", isTabTitle: true) {
          SlotBlock(title: "Content", subtitle: "Full height (.alone)", tint: NessaColor.accent)
            .padding(NessaSpacing.md)
        }
      } sideBar: {
        SlotBlock(title: "SideBar", subtitle: "Below 196 pt clock", tint: NessaColor.added)
      }
      .environment(\.nessaScreenInsets, EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 84))
    }
  }
}

private struct SlotBlock: View {
  let title: String
  let subtitle: String?
  let tint: Color

  var body: some View {
    VStack(spacing: NessaSpacing.xxs) {
      Text(title)
        .nessaFont(.textSemibold)
        .foregroundStyle(NessaColor.ink)
      if let subtitle {
        Text(subtitle)
          .nessaFont(.age)
          .foregroundStyle(NessaColor.quietInk)
      }
    }
    .multilineTextAlignment(.center)
    .padding(NessaSpacing.sm)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(
      tint.opacity(0.18),
      in: RoundedRectangle(cornerRadius: NessaRadius.card, style: .continuous)
    )
    .overlay(
      RoundedRectangle(cornerRadius: NessaRadius.card, style: .continuous)
        .strokeBorder(tint.opacity(0.45), lineWidth: 1)
    )
  }
}

// MARK: - Previews

#Preview("Layouts Gallery — Dark") {
  NavigationStack {
    LayoutsGalleryView()
  }
  .preferredColorScheme(.dark)
}

#Preview("Layouts Gallery — Light") {
  NavigationStack {
    LayoutsGalleryView()
  }
  .preferredColorScheme(.light)
}
#endif
