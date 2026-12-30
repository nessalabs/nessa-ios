import SwiftUI

/// Open things side by side, each with its own close button, and one button for a new one.
public struct NessaTabStrip: View {
  public struct Item: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public init(id: String, title: String) {
      self.id = id
      self.title = title
    }
  }

  @Environment(\.nessaMetrics) private var metrics
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private let items: [Item]
  private let selection: String
  private let newLabel: String
  private let onSelect: (String) -> Void
  private let onClose: (String) -> Void
  private let onNew: () -> Void

  public init(
    _ items: [Item], selection: String, newLabel: String = "New tab",
    onSelect: @escaping (String) -> Void, onClose: @escaping (String) -> Void,
    onNew: @escaping () -> Void
  ) {
    self.items = items
    self.selection = selection
    self.newLabel = newLabel
    self.onSelect = onSelect
    self.onClose = onClose
    self.onNew = onNew
  }

  public var body: some View {
    ScrollViewReader { scroll in
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: NessaSpacing.xxs) {
          ForEach(items) { item in tab(item).id(item.id) }
          NessaIconButton(.plus, accessibilityLabel: newLabel, action: onNew)
        }
      }
      .onAppear { scroll.scrollTo(selection) }
      .onChange(of: selection) { _, next in
        withAnimation(reduceMotion ? nil : NessaMotion.standard()) { scroll.scrollTo(next) }
      }
    }
  }

  private func tab(_ item: Item) -> some View {
    let chosen = item.id == selection
    return HStack(spacing: 0) {
      Button {
        onSelect(item.id)
      } label: {
        Text(item.title)
          .nessaFont(.secondLine)
          .foregroundStyle(chosen ? NessaColor.ink : NessaColor.quietInk)
          .lineLimit(1)
          .frame(maxWidth: 170, minHeight: metrics.minTapTarget, alignment: .leading)
          .padding(.leading, NessaSpacing.sm)
          .contentShape(Rectangle())
      }
      .buttonStyle(.nessaPress)
      .accessibilityAddTraits(chosen ? .isSelected : [])
      Button {
        onClose(item.id)
      } label: {
        NessaIcon(.close, size: 12, weight: 1.8)
          .foregroundStyle(NessaColor.quietInk)
          .frame(width: 36, height: metrics.minTapTarget)
          .contentShape(Rectangle())
      }
      .buttonStyle(.nessaPress)
      .accessibilityLabel("Close \(item.title)")
    }
    .background {
      RoundedRectangle(cornerRadius: NessaRadius.control, style: .continuous)
        .fill(chosen ? NessaColor.surface : .clear)
        .padding(.vertical, NessaSpacing.xxs)
    }
  }
}

#Preview("TabStrip") {
  NessaTabStrip(
    [.init(id: "1", title: "Desktop app, local"), .init(id: "2", title: "useSyncExternalStore")],
    selection: "2", onSelect: { _ in }, onClose: { _ in }, onNew: {}
  )
  .padding(NessaSpacing.lg)
  .background(NessaColor.ground)
}
