#if DEBUG
import SwiftUI

/// Debug-only design system gallery listing token and component showcase pages.
public struct NessaGalleryView: View {
  public init() {}

  public var body: some View {
    NavigationStack {
      List {
        Section {
          NavigationLink {
            TokensGalleryView()
          } label: {
            VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
              Text("Tokens")
                .font(NessaType.textSemibold)
                .foregroundStyle(NessaColor.ink)
              Text("Colors, type, spacing, radii, and phone/Duo metrics")
                .font(NessaType.secondLine)
                .foregroundStyle(NessaColor.quietInk)
            }
            .padding(.vertical, NessaSpacing.xxs)
          }
          .listRowBackground(NessaColor.surface)
        } header: {
          Text("Foundation")
            .font(NessaType.age)
            .foregroundStyle(NessaColor.quietInk)
        }
      }
      .scrollContentBackground(.hidden)
      .background(NessaColor.ground)
      .navigationTitle("Design System")
    }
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
