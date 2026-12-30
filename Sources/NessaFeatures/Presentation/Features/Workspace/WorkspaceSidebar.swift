import NessaDesignSystem
import SwiftUI

/// The sidebar of an opened iPhone Duo. `title` is the app's name, or the choice of computers.
struct WorkspaceSidebar<Title: View>: View {
  let values: WorkspaceSidebarValues
  let actions: WorkspaceSidebarActions
  @ViewBuilder let title: Title

  private static var icon: CGFloat { 18 }

  var body: some View {
    NessaSidebarFrame(onHide: actions.hide) {
      title
    } rows: {
      ForEach(WorkspaceSidebarValues.tabs, id: \.self) { tab in
        row(tab.title, .tab(tab), count: tab == .today ? values.questions : 0) {
          NessaIcon(tab.icon, size: Self.icon).foregroundStyle(NessaColor.ink)
        }
      }
      if values.groups.contains(where: { !$0.projects.isEmpty }) {
        NessaSidebarHeading("Projects")
        ForEach(values.groups) { group in
          if let title = group.title { NessaSidebarHeading(title) }
          ForEach(group.projects) { project in
            row(project.name, .project(project.id), asks: project.asks) {
              NessaLetterTile(project.name)
            }
          }
        }
      }
      if values.hasLoose {
        row("Not in a project", .loose) {
          NessaLetterTile("Not in a project", icon: .chat)
        }
        .padding(.top, NessaSpacing.sm)
      }
    } foot: {
      HStack(spacing: NessaSpacing.xs) {
        NessaIconButton(
          .person, variant: .filled, accessibilityLabel: "Settings", action: actions.settings)
        Spacer(minLength: 0)
        NessaMainButton("New chat", icon: .plus, isFullWidth: false, action: actions.newChat)
          .disabled(!values.canStart)
      }
    }
  }

  private func row(
    _ name: String, _ place: WorkspaceSidebarValues.Place, count: Int = 0, asks: Bool = false,
    @ViewBuilder mark: () -> some View
  ) -> some View {
    NessaSidebarRow(
      name, count: count, asks: asks, lit: values.place == place,
      action: { actions.open(place) }, mark: mark)
  }
}

#if DEBUG
  #Preview("Duo sidebar — Dark") {
    let gateway = GatewayID.standIn("preview")
    WorkspaceSidebar(
      values: WorkspaceSidebarValues(
        questions: 3,
        groups: [
          .init(
            id: "all", title: nil,
            projects: ["Desktop app", "iPhone app", "Gateway", "Website"].map {
              .init(
                id: GatewayItemID(gateway: gateway, raw: $0), name: $0, asks: $0 == "Gateway")
            })
        ],
        hasLoose: true, place: .tab(.today)),
      actions: WorkspaceSidebarActions(hide: {})
    ) {
      Text("Nessa").nessaFont(.tabTitle).foregroundStyle(NessaColor.ink)
    }
    .environment(\.nessaMetrics, .duo)
    .frame(width: 220, height: 669)
    .preferredColorScheme(.dark)
  }
#endif
