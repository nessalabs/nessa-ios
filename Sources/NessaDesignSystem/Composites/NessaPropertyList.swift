import SwiftUI

/// Plain value describing one key-value row inside a ``NessaPropertyList``.
public struct NessaPropertyItem: Identifiable, Sendable, Equatable, Hashable {
  public let id: String
  public let label: String
  public let value: String
  public let showsChevron: Bool

  public init(
    id: String,
    label: String,
    value: String,
    showsChevron: Bool = false
  ) {
    self.id = id
    self.label = label
    self.value = value
    self.showsChevron = showsChevron
  }
}

/// One key-value row inside a ``NessaPropertyList``, stacking vertically under
/// accessibility text sizes so neither label nor value truncates.
public struct NessaPropertyRow: View {
  @Environment(\.nessaMetrics) private var metrics
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  private let label: String
  private let value: String
  private let showsChevron: Bool
  private let action: (() -> Void)?

  public init(
    label: String,
    value: String,
    showsChevron: Bool = false,
    action: (() -> Void)? = nil
  ) {
    self.label = label
    self.value = value
    self.showsChevron = showsChevron
    self.action = action
  }

  public var body: some View {
    if let action {
      Button(action: action) {
        rowContent
          .contentShape(Rectangle())
      }
      .buttonStyle(.nessaPress)
    } else {
      rowContent
    }
  }

  private var rowContent: some View {
    Group {
      if dynamicTypeSize.isAccessibilitySize {
        HStack(alignment: .center, spacing: NessaSpacing.sm) {
          VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
            Text(label)
              .nessaFont(.text)
              .foregroundStyle(NessaColor.ink)
            Text(value)
              .nessaFont(.secondLine)
              .foregroundStyle(NessaColor.quietInk)
          }
          Spacer(minLength: NessaSpacing.xs)
          if showsChevron {
            NessaIcon(.chevronRight, size: 16)
              .foregroundStyle(NessaColor.quietInk)
          }
        }
      } else {
        HStack(alignment: .center, spacing: NessaSpacing.sm) {
          Text(label)
            .nessaFont(.text)
            .foregroundStyle(NessaColor.ink)
          Spacer(minLength: NessaSpacing.sm)
          Text(value)
            .nessaFont(.secondLine)
            .foregroundStyle(NessaColor.quietInk)
            .multilineTextAlignment(.trailing)
          if showsChevron {
            NessaIcon(.chevronRight, size: 16)
              .foregroundStyle(NessaColor.quietInk)
          }
        }
      }
    }
    .padding(.horizontal, NessaSpacing.md)
    .padding(.vertical, NessaSpacing.sm)
    .frame(maxWidth: .infinity, minHeight: metrics.minTapTarget, alignment: .leading)
    .accessibilityElement(children: .combine)
  }
}

/// Grouped key-value rows presented inside a ``NessaCard`` with `NessaColor.hairline` dividers.
public struct NessaPropertyList<Content: View>: View {
  private let content: Content

  public init(@ViewBuilder content: () -> Content) {
    self.content = content()
  }

  public var body: some View {
    NessaCard(padding: 0) {
      VStack(spacing: 0) {
        content
      }
    }
  }
}

extension NessaPropertyList where Content == NessaPropertyItemsContent {
  /// Data-driven initializer that inserts `NessaColor.hairline` dividers between items.
  public init(
    items: [NessaPropertyItem],
    onSelect: ((NessaPropertyItem) -> Void)? = nil
  ) {
    self.init {
      NessaPropertyItemsContent(items: items, onSelect: onSelect)
    }
  }
}

public struct NessaPropertyItemsContent: View {
  private let items: [NessaPropertyItem]
  private let onSelect: ((NessaPropertyItem) -> Void)?

  init(items: [NessaPropertyItem], onSelect: ((NessaPropertyItem) -> Void)?) {
    self.items = items
    self.onSelect = onSelect
  }

  public var body: some View {
    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
      if index > 0 {
        Rectangle()
          .fill(NessaColor.hairline)
          .frame(height: 1)
          .padding(.leading, NessaSpacing.md)
      }

      if let onSelect, item.showsChevron {
        NessaPropertyRow(
          label: item.label,
          value: item.value,
          showsChevron: true
        ) {
          onSelect(item)
        }
      } else {
        NessaPropertyRow(
          label: item.label,
          value: item.value,
          showsChevron: item.showsChevron
        )
      }
    }
  }
}

// MARK: - Previews

private struct NessaPropertyListPreview: View {
  private let items: [NessaPropertyItem] = [
    .init(id: "project", label: "Project", value: "nessa-ios", showsChevron: true),
    .init(id: "agent", label: "Agent", value: "Claude", showsChevron: true),
    .init(id: "branch", label: "Branch", value: "ios-v2"),
    .init(id: "machine", label: "Workstation", value: "MacBook Pro (Studio)"),
  ]

  var body: some View {
    VStack(spacing: NessaSpacing.md) {
      NessaPropertyList(items: items) { _ in }
      NessaPropertyList(items: [])
    }
    .padding(NessaSpacing.md)
    .background(NessaColor.ground)
  }
}

#Preview("PropertyList — Dark") {
  NessaPropertyListPreview()
    .preferredColorScheme(.dark)
}

#Preview("PropertyList — Light") {
  NessaPropertyListPreview()
    .preferredColorScheme(.light)
}

#Preview("PropertyList — Accessibility XXL") {
  NessaPropertyListPreview()
    .environment(\.dynamicTypeSize, .accessibility3)
    .preferredColorScheme(.dark)
}
