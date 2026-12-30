import SwiftUI

/// One action of a screen or a layout: an icon with a name. With a `menu` it opens those
/// actions, where a `chosen` one has the check mark.
public struct NessaAction: Identifiable {
  public let id: String
  public let icon: NessaIconName
  /// Whether it is on, for an action that switches something; nil for one that only does it.
  public let switched: Bool?
  public var chosen: Bool { switched == true }
  public var enabled = true
  public let run: () -> Void
  public var menu: [NessaAction] = []
  public init(
    _ name: String, icon: NessaIconName, chosen: Bool? = nil, enabled: Bool = true,
    run: @escaping () -> Void
  ) {
    self.id = name
    self.icon = icon
    switched = chosen
    self.enabled = enabled
    self.run = run
  }
  public init(_ name: String, icon: NessaIconName, menu: [NessaAction]) {
    self.init(name, icon: icon, enabled: !menu.isEmpty) {}
    self.menu = menu
  }
}

/// Actions as bare icons, for a bar, a title's line or the edge of an opened Duo.
public struct NessaActionButtons: View {
  /// Where the icons stand, which decides how much room each takes.
  public enum Place {
    /// The system's own bar, which gives each icon its size and its glass.
    case bar
    /// Beside a title.
    case title
    /// Under one another on the right edge, closer together where the edge is short.
    case edge
  }
  private let actions: [NessaAction]
  private let place: Place
  @Environment(\.nessaScreenPlacement) private var placement
  public init(_ actions: [NessaAction], in place: Place) {
    self.actions = actions
    self.place = place
  }

  public var body: some View {
    ForEach(actions) { action in
      Group {
        if action.menu.isEmpty {
          if place == .bar, action.switched != nil {
            // The system marks what is on by itself; of a label it takes the picture and the name.
            Toggle(isOn: Binding(get: { action.chosen }, set: { _ in action.run() })) {
              label(action)
            }
          } else {
            Button(action: action.run) { label(action) }
          }
        } else {
          Menu {
            ForEach(action.menu) { item in
              Button(action: item.run) {
                if item.chosen { Label(item.id, systemImage: "checkmark") } else { Text(item.id) }
              }
              .disabled(!item.enabled)
            }
          } label: {
            label(action)
          }
        }
      }
      .modifier(Press(own: place != .bar))
      .disabled(!action.enabled)
      .accessibilityLabel(action.id)
      .accessibilityAddTraits(action.chosen ? .isSelected : [])
    }
  }

  @ViewBuilder private func label(_ action: NessaAction) -> some View {
    switch place {
    case .bar:
      NessaBarLabel(name: action.id, icon: action.icon)
    case .title:
      icon(action, lit: action.chosen ? NessaColor.accentInk : NessaColor.ink)
        // Columns of an opened Duo have less room.
        .frame(
          width: placement == .alone ? NessaSpacing.minTapTarget : WorkScreenStyle.listAction,
          height: WorkStyle.tabHeight)
        .contentShape(Rectangle())
    case .edge:
      icon(action, lit: action.chosen ? NessaColor.ink : NessaColor.quietInk)
        .frame(width: WorkScreenStyle.edgeMark, height: WorkScreenStyle.edgeMark)
        .background(action.chosen ? NessaColor.optionChosen : .clear, in: Circle())
        .frame(width: WorkStyle.tabHeight)
        .frame(minHeight: WorkScreenStyle.edgeMark, maxHeight: WorkStyle.tabHeight)
        .contentShape(Rectangle())
    }
  }

  /// The system's bar answers a press itself.
  private struct Press: ViewModifier {
    let own: Bool
    func body(content: Content) -> some View {
      if own { content.buttonStyle(.nessaPress) } else { content }
    }
  }

  private func icon(_ action: NessaAction, lit: Color) -> some View {
    NessaIcon(action.icon, size: WorkStyle.tabIcon).foregroundStyle(lit)
  }
}
