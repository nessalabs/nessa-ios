import SwiftUI

/// One tab of ``NessaTabShell``.
public struct NessaTabItem<ID: Hashable>: Identifiable {
  public let id: ID
  public let title: String
  public let icon: NessaIconName
  /// How much waits there; 0 shows nothing.
  public let count: Int

  public init(id: ID, title: String, icon: NessaIconName, count: Int = 0) {
    self.id = id
    self.title = title
    self.icon = icon
    self.count = count
  }
}

/// Shell for windows one page wide: a phone, a closed Duo, or one half of an opened one.
///
/// The bar is the system's own, so it is glass, answers a drag across the tabs, and stands where
/// the system keeps room for it: at the foot, or in the outer edge of a Duo's window. The button
/// at its end starts something new and is never a page of its own.
public struct NessaTabShell<ID: Hashable, Page: View>: View {
  private enum Choice: Hashable {
    case tab(ID)
    case new
  }

  private let items: [NessaTabItem<ID>]
  @Binding private var selection: ID
  private let newTitle: String
  private let onNew: () -> Void
  private let page: (ID) -> Page

  /// `selection` is set again when the tab in view is tapped once more.
  public init(
    items: [NessaTabItem<ID>], selection: Binding<ID>, newTitle: String = "New chat",
    onNew: @escaping () -> Void, @ViewBuilder page: @escaping (ID) -> Page
  ) {
    self.items = items
    _selection = selection
    self.newTitle = newTitle
    self.onNew = onNew
    self.page = page
    NessaTabBadge.style()
  }

  public var body: some View {
    TabView(selection: choice) {
      ForEach(items) { item in
        Tab(value: Choice.tab(item.id)) {
          page(item.id)
        } label: {
          label(item.title, icon: item.icon)
        }
        .badge(item.count)
      }
      // The role that stands apart from the others at the bar's end.
      Tab(value: Choice.new, role: .search) {
        Color.clear
      } label: {
        label(newTitle, icon: .compose)
      }
    }
    .environment(\.nessaScreenPlacement, .alone)
    .environment(\.nessaMetrics, .phone)
  }

  private var choice: Binding<Choice> {
    Binding(
      get: { .tab(selection) },
      set: { choice in
        switch choice {
        case .tab(let id): selection = id
        case .new: onNew()
        }
      })
  }

  private func label(_ title: String, icon: NessaIconName) -> some View {
    Label { Text(title) } icon: { NessaIconImage(icon) }
  }
}

extension View {
  /// Puts the tab bar away while this page is open.
  public func nessaTabBarHidden(_ hidden: Bool) -> some View {
    #if os(iOS)
      toolbarVisibility(hidden ? .hidden : .automatic, for: .tabBar)
    #else
      self
    #endif
  }
}

/// A Nessa icon where only a picture is taken, as in the system's tab bar, in the color given
/// there.
private struct NessaIconImage: View {
  private let name: NessaIconName
  init(_ name: NessaIconName) { self.name = name }

  var body: some View {
    #if canImport(UIKit)
      if let picture = Self.picture(of: name) {
        Image(uiImage: picture).renderingMode(.template)
      }
    #else
      NessaIcon(name)
    #endif
  }

  #if canImport(UIKit)
    @MainActor private static var pictures: [NessaIconName: UIImage] = [:]

    @MainActor private static func picture(of name: NessaIconName) -> UIImage? {
      if let drawn = pictures[name] { return drawn }
      let renderer = ImageRenderer(content: NessaIcon(name, size: size).foregroundStyle(.black))
      // The sharpest screen; the others scale it down.
      renderer.scale = 3
      let picture = renderer.uiImage
      pictures[name] = picture
      return picture
    }

    private static let size: CGFloat = 24
  #endif
}

/// The system's count is red; ours is as quiet as every other one.
@MainActor private enum NessaTabBadge {
  static func style() {
    #if canImport(UIKit)
      let item = UITabBarItem.appearance()
      item.badgeColor = UIColor(NessaColor.ink)
      item.setBadgeTextAttributes([.foregroundColor: UIColor(NessaColor.ground)], for: .normal)
    #endif
  }
}

// MARK: - Previews

private struct NessaTabShellPreview: View {
  @State private var tab = "Today"

  var body: some View {
    NessaTabShell(
      items: [
        .init(id: "Today", title: "Today", icon: .today, count: 2),
        .init(id: "Projects", title: "Projects", icon: .folder),
        .init(id: "Tasks", title: "Tasks", icon: .tasks),
        .init(id: "Artifacts", title: "Artifacts", icon: .artifact),
      ], selection: $tab, onNew: {}
    ) { tab in
      NessaScreenFrame(tab, isTabTitle: true) {
        RoundedRectangle(cornerRadius: NessaRadius.card, style: .continuous)
          .fill(NessaColor.surface)
          .padding(NessaSpacing.md)
      }
    }
    .tint(NessaColor.ink)
  }
}

#Preview("TabShell — Dark") {
  NessaTabShellPreview().preferredColorScheme(.dark)
}

#Preview("TabShell — Light") {
  NessaTabShellPreview().preferredColorScheme(.light)
}
