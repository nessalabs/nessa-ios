#if DEBUG
import SwiftUI

/// Debug-only design system gallery listing all foundation, primitive, composite,
/// and layout showcase pages with a live appearance toggle.
public struct NessaGalleryView: View {
  private enum AppearanceChoice: String, CaseIterable, Hashable {
    case system = "System"
    case dark = "Dark"
    case light = "Light"

    var colorScheme: ColorScheme? {
      switch self {
      case .system: nil
      case .dark: .dark
      case .light: .light
      }
    }
  }

  @State private var appearance: AppearanceChoice = .system

  public init() {}

  public var body: some View {
    NavigationStack {
      List {
        Section {
          NessaSegments(
            options: AppearanceChoice.allCases,
            selection: $appearance
          ) { $0.rawValue }
          .frame(maxWidth: .infinity, alignment: .center)
          .listRowBackground(Color.clear)
          .listRowInsets(EdgeInsets(top: NessaSpacing.xs, leading: 0, bottom: NessaSpacing.xs, trailing: 0))
        } header: {
          Text("Appearance")
            .font(NessaType.age)
            .foregroundStyle(NessaColor.quietInk)
        }

        Section {
          galleryLink(
            title: "Tokens",
            detail: "Colors, type, spacing, radii, and phone/Duo metrics"
          ) {
            TokensGalleryView()
          }

          galleryLink(
            title: "Primitives",
            detail: "Buttons, segments, rows, cards, fields, avatars, switches, and empty places"
          ) {
            PrimitivesGalleryView()
          }

          galleryLink(
            title: "Composites",
            detail: "Bottom bar, tabs, side icons, message box, step/property/option lists, sheets, and folding groups"
          ) {
            CompositesGalleryView()
          }

          galleryLink(
            title: "Layouts",
            detail: "Screen frame, phone shell, workspace shell, and closed Duo shell"
          ) {
            LayoutsGalleryView()
          }
        } header: {
          Text("Pages")
            .font(NessaType.age)
            .foregroundStyle(NessaColor.quietInk)
        }
      }
      .scrollContentBackground(.hidden)
      .background(NessaColor.ground)
      .navigationTitle("Design System")
    }
    .preferredColorScheme(appearance.colorScheme)
  }

  private func galleryLink<Destination: View>(
    title: String,
    detail: String,
    @ViewBuilder destination: @escaping () -> Destination
  ) -> some View {
    NavigationLink {
      destination()
        .preferredColorScheme(appearance.colorScheme)
    } label: {
      VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
        Text(title)
          .font(NessaType.textSemibold)
          .foregroundStyle(NessaColor.ink)
        Text(detail)
          .font(NessaType.secondLine)
          .foregroundStyle(NessaColor.quietInk)
      }
      .padding(.vertical, NessaSpacing.xxs)
    }
    .listRowBackground(NessaColor.surface)
  }
}

#Preview("Gallery — Dark") {
  NessaGalleryView()
    .preferredColorScheme(.dark)
}

#Preview("Gallery — Light") {
  NessaGalleryView()
    .preferredColorScheme(.light)
}
#endif
