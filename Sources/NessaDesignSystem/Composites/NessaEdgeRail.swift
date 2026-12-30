import SwiftUI

/// The right edge of an opened Duo: the places of the project one thing belongs to, under the
/// clock, and what can be done with the thing itself at the foot, where the thumb is.
public struct NessaEdgeRail: View {
  private let places: [NessaAction]
  private let actions: [NessaAction]
  @Environment(\.nessaScreenInsets) private var insets

  public init(places: [NessaAction], actions: [NessaAction]) {
    self.places = places
    self.actions = actions
  }

  public var body: some View {
    VStack(spacing: 0) {
      VStack(spacing: WorkScreenStyle.railGap) { NessaActionButtons(places, in: .edge) }
        .accessibilityElement(children: .contain)
      Spacer(minLength: actions.isEmpty ? 0 : NessaSpacing.sm)
      VStack(spacing: WorkScreenStyle.railGap) { NessaActionButtons(actions, in: .edge) }
        .accessibilityElement(children: .contain)
    }
    .padding(.top, WorkScreenStyle.railTop(insets))
    .padding(.bottom, NessaSpacing.xs)
    .frame(width: max(WorkScreenStyle.rail, insets.trailing))
    .frame(maxHeight: .infinity)
    // The icons stay where they are while someone types beside them.
    .ignoresSafeArea(.keyboard)
  }
}

#Preview("EdgeRail — Dark") {
  NessaEdgeRail(
    places: [
      NessaAction("Chats", icon: .chat, chosen: true) {},
      NessaAction("Files", icon: .folder) {},
      NessaAction("GitHub", icon: .pull) {},
      NessaAction("Terminal", icon: .terminal) {},
      NessaAction("Browser", icon: .site) {},
      NessaAction("Handoffs", icon: .handoff) {},
    ],
    actions: [
      NessaAction("Chat details", icon: .details) {},
      NessaAction("Expand", icon: .expand) {},
    ]
  )
  .environment(\.nessaScreenInsets, EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 84))
  .frame(height: 635)
  .background(NessaColor.ground)
  .preferredColorScheme(.dark)
}
