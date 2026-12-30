import SwiftUI

private struct NessaClosePanelKey: EnvironmentKey {
  static var defaultValue: (@MainActor () -> Void)? { nil }
}

extension EnvironmentValues {
  /// Closes the panel this content stands in; nil in a sheet, which the system dismisses.
  public var nessaClosePanel: (@MainActor () -> Void)? {
    get { self[NessaClosePanelKey.self] }
    set { self[NessaClosePanelKey.self] = newValue }
  }
}

extension View {
  /// Shows more about what is on screen: a sheet from below on a phone, and on an opened Duo a
  /// panel floating at the foot of the thing's own column, so the lists beside it stay in use.
  public func nessaPanel<Item: Identifiable, Panel: View>(
    item: Binding<Item?>, @ViewBuilder panel: @escaping (Item) -> Panel
  ) -> some View where Item.ID: Sendable {
    modifier(NessaPanelPresentation(item: item, panel: panel))
  }

  public func nessaPanel<Panel: View>(
    isPresented: Binding<Bool>, @ViewBuilder panel: @escaping () -> Panel
  ) -> some View {
    nessaPanel(
      item: Binding(
        get: { isPresented.wrappedValue ? NessaOnlyPanel() : nil },
        set: { isPresented.wrappedValue = $0 != nil })
    ) { _ in panel() }
  }
}

private struct NessaOnlyPanel: Identifiable {
  let id = 0
}

private struct NessaPanelPresentation<Item: Identifiable, Panel: View>: ViewModifier {
  @Binding var item: Item?
  let panel: (Item) -> Panel
  @Environment(\.nessaScreenPlacement) private var placement
  @Environment(\.nessaMetrics) private var metrics
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func body(content: Content) -> some View {
    if placement == .detail {
      content.overlay {
        GeometryReader { room in
          ZStack(alignment: .bottom) {
            if let item {
              // A tap beside the panel closes it, as it does beside a sheet.
              Color.clear.contentShape(Rectangle()).onTapGesture(perform: close)
                .accessibilityHidden(true)
              floating(item, height: room.size.height)
            }
          }
          .frame(width: room.size.width, height: room.size.height, alignment: .bottom)
        }
        .animation(
          reduceMotion ? NessaMotion.standard() : NessaMotion.enter, value: item?.id)
      }
    } else {
      content.sheet(item: $item, content: panel)
    }
  }

  private func floating(_ item: Item, height: CGFloat) -> some View {
    let shape = RoundedRectangle(cornerRadius: metrics.sheetRadius, style: .continuous)
    return panel(item)
      .environment(\.nessaClosePanel, close)
      .frame(maxHeight: height * NessaPanelLayout.share)
      .background(NessaColor.sheet, in: shape)
      .clipShape(shape)
      .overlay { shape.strokeBorder(NessaColor.hairline, lineWidth: NessaPanelLayout.edge) }
      .shadow(color: NessaColor.shadow, radius: NessaPanelLayout.shadow, y: NessaSpacing.xs)
      .padding(.horizontal, NessaSpacing.sm)
      .padding(.bottom, NessaSpacing.xs)
      .accessibilityAddTraits(.isModal)
      .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
  }

  private func close() { item = nil }
}

private enum NessaPanelLayout {
  /// How much of the column's height the panel takes: what it is about stays in sight above it.
  static let share: CGFloat = 0.8
  static let edge: CGFloat = 0.5
  static let shadow: CGFloat = 24
}
