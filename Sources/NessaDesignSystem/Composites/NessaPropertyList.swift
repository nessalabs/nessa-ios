import SwiftUI

/// Plain value describing one key-value row inside a ``NessaPropertyList``.
public struct NessaPropertyItem: Identifiable, Sendable, Equatable, Hashable {
  /// One value the property can take, in the menu behind its row.
  public struct Choice: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let title: String

    public init(id: String, title: String) {
      self.id = id
      self.title = title
    }
  }

  public let id: String
  public let label: String
  public let value: String
  public let showsChevron: Bool
  /// What a menu offers, the current value included; empty where nothing is chosen here.
  public let choices: [Choice]
  public let chosen: Choice.ID?

  public init(
    id: String,
    label: String,
    value: String,
    showsChevron: Bool = false,
    choices: [Choice] = [],
    chosen: Choice.ID? = nil
  ) {
    self.id = id
    self.choices = choices
    self.chosen = chosen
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
  private let chevron: NessaIconName
  private let action: (() -> Void)?

  public init(
    label: String,
    value: String,
    showsChevron: Bool = false,
    chevron: NessaIconName = .chevronRight,
    action: (() -> Void)? = nil
  ) {
    self.chevron = chevron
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
            NessaIcon(chevron, size: 16)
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
            NessaIcon(chevron, size: 16)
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
  /// Data-driven initializer that inserts `NessaColor.hairline` dividers between items. An item
  /// with choices opens them as a menu and answers with the one picked.
  public init(
    items: [NessaPropertyItem],
    onSelect: ((NessaPropertyItem) -> Void)? = nil,
    onChoose: @escaping (NessaPropertyItem, NessaPropertyItem.Choice.ID) -> Void = { _, _ in }
  ) {
    self.init {
      NessaPropertyItemsContent(items: items, onSelect: onSelect, onChoose: onChoose)
    }
  }
}

public struct NessaPropertyItemsContent: View {
  private let items: [NessaPropertyItem]
  private let onSelect: ((NessaPropertyItem) -> Void)?
  private let onChoose: (NessaPropertyItem, NessaPropertyItem.Choice.ID) -> Void

  init(
    items: [NessaPropertyItem], onSelect: ((NessaPropertyItem) -> Void)?,
    onChoose: @escaping (NessaPropertyItem, NessaPropertyItem.Choice.ID) -> Void
  ) {
    self.onChoose = onChoose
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

      if !item.choices.isEmpty {
        Menu {
          ForEach(item.choices) { choice in
            Button { if choice.id != item.chosen { onChoose(item, choice.id) } } label: {
              if choice.id == item.chosen {
                Label(choice.title, systemImage: "checkmark")
              } else {
                Text(choice.title)
              }
            }
          }
        } label: {
          NessaPropertyRow(
            label: item.label, value: item.value, showsChevron: true, chevron: .chevronDown)
            .contentShape(Rectangle())
        }
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .accessibilityLabel("\(item.label), \(item.value)")
      } else if let onSelect, item.showsChevron {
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
