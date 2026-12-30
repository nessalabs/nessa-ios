import SwiftUI

/// One thing a list can be narrowed by: its choices, and the chosen one (nil for all of them).
public struct NessaFilterSection: Identifiable {
  public struct Option: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public init(id: String, title: String) {
      self.id = id
      self.title = title
    }
  }

  public let title: String
  public let all: String
  public let options: [Option]
  public let selection: Binding<String?>
  public var id: String { title }

  public init(_ title: String, all: String, options: [Option], selection: Binding<String?>) {
    self.title = title
    self.all = all
    self.options = options
    self.selection = selection
  }
}

/// The filter button of a list: one icon beside the title, lit while the list is narrowed. Of
/// several sections each is a menu of its own, so a long list of projects takes no room.
public struct NessaFilterMenu: View {
  @Environment(\.nessaMetrics) private var metrics

  private let label: String
  private let sections: [NessaFilterSection]

  public init(_ label: String, sections: [NessaFilterSection]) {
    self.label = label
    self.sections = sections
  }

  private var active: [String] {
    sections.compactMap { section in
      section.options.first { $0.id == section.selection.wrappedValue }?.title
    }
  }

  /// The only section needs no menu of its own.
  private var isSingle: Bool { sections.count == 1 }

  private func choices(of section: NessaFilterSection) -> some View {
    Picker(section.title, selection: section.selection) {
      Text(section.all).tag(String?.none)
      ForEach(section.options) { option in
        Text(option.title).tag(String?.some(option.id))
      }
    }
  }

  public var body: some View {
    Menu {
      ForEach(sections) { section in
        if !section.options.isEmpty {
          if isSingle {
            choices(of: section).pickerStyle(.inline)
          } else {
            choices(of: section).pickerStyle(.menu)
          }
        }
      }
      if !active.isEmpty, !isSingle {
        Divider()
        Button("Clear filters") {
          for section in sections { section.selection.wrappedValue = nil }
        }
      }
    } label: {
      NessaIcon(.filter, size: (metrics.roundButtonSize * 0.48).rounded())
        .foregroundStyle(active.isEmpty ? NessaColor.ink : NessaColor.ground)
        .frame(width: metrics.roundButtonSize, height: metrics.roundButtonSize)
        .background(active.isEmpty ? NessaColor.control : NessaColor.ink, in: Circle())
        .frame(minWidth: metrics.minTapTarget, minHeight: metrics.minTapTarget)
        .contentShape(Circle())
    }
    .menuIndicator(.hidden)
    .menuOrder(.fixed)
    .buttonStyle(.nessaPress)
    .accessibilityLabel(label)
    .accessibilityValue(active.isEmpty ? "Off" : active.joined(separator: ", "))
  }
}

#Preview("FilterMenu — Dark") {
  @Previewable @State var kind: String?
  NessaFilterMenu(
    "Filter artifacts",
    sections: [
      NessaFilterSection(
        "Kind", all: "Every kind",
        options: [.init(id: "docs", title: "Docs"), .init(id: "pages", title: "Pages")],
        selection: $kind)
    ]
  )
  .padding(NessaSpacing.lg)
  .background(NessaColor.ground)
  .preferredColorScheme(.dark)
}
