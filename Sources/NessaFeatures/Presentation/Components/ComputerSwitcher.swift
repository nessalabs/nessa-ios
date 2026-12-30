import NessaDesignSystem
import SwiftUI

extension ComputerKind {
  /// SF Symbol naming what kind of computer or gateway this entry is.
  var symbolName: String {
    switch self {
    case .mac: return "display"
    case .organization: return "building.2"
    case .gateway: return "server.rack"
    }
  }
}

/// Display helpers shared by computer switchers, choosers, and project group headers.
enum ComputerDisplay {
  /// Short status text shown next to a computer only when it is not connected.
  static func nonConnectedStatus(_ status: GatewayConnectionState) -> String? {
    guard status != .connected else { return nil }
    return DeviceStatus.label(status)
  }

  /// The computers as a list's filter, for the tabs, which have no sidebar to choose one in.
  @MainActor static func filterSection(of gateways: GatewaysViewModel) -> NessaFilterSection {
    NessaFilterSection(
      "Computer", all: "Every computer",
      options: gateways.computers.map { computer in
        let status = nonConnectedStatus(computer.status)
        return .init(
          id: computer.gatewayID.rawValue,
          title: status.map { "\(computer.label) (\($0))" } ?? computer.label)
      },
      selection: Binding(
        get: {
          guard case .one(let id) = gateways.shownFilter else { return nil }
          return id.rawValue
        },
        set: { gateways.setFilter($0.flatMap(GatewayID.init(rawValue:)).map(ComputerFilter.one) ?? .all) }
      ))
  }

  /// Plain switcher label for the active filter: `"All"` or the chosen computer's name.
  static func filterLabel(for filter: ComputerFilter, computers: [Computer]) -> String {
    switch filter {
    case .all:
      return "All"
    case .one(let gatewayID):
      return computers.first(where: { $0.gatewayID == gatewayID })?.label ?? "All"
    }
  }
}

/// Reusable menu row for computer filter and chooser menus: kind icon, name, optional
/// non-connected status subtitle, and a checkmark when selected.
struct ComputerMenuRow: View {
  let title: String
  let symbol: String
  var status: String? = nil
  let selected: Bool
  let action: () -> Void

  var body: some View {
    Toggle(isOn: Binding(get: { selected }, set: { _ in action() })) {
      if let status {
        Label(title, systemImage: symbol)
        Text(status)
      } else {
        Label(title, systemImage: symbol)
      }
    }
  }
}

/// Plain-text switcher ("All ▾" / "<computer name> ▾") opening an anchored SwiftUI Menu.
/// The title of an opened Duo's sidebar. Only shown when 2 or more computers are present.
struct ComputerFilterMenu: View {
  var gateways: GatewaysViewModel
  let font: Font

  private var shownFilter: ComputerFilter { gateways.shownFilter }
  private var computers: [Computer] { gateways.computers }
  private var label: String {
    ComputerDisplay.filterLabel(for: shownFilter, computers: computers)
  }

  var body: some View {
    Menu {
      ComputerMenuRow(
        title: "All",
        symbol: "square.grid.2x2",
        selected: shownFilter == .all
      ) {
        gateways.setFilter(.all)
      }
      Divider()
      ForEach(computers) { computer in
        ComputerMenuRow(
          title: computer.label,
          symbol: computer.kind.symbolName,
          status: ComputerDisplay.nonConnectedStatus(computer.status),
          selected: shownFilter == .one(computer.gatewayID)
        ) {
          gateways.setFilter(.one(computer.gatewayID))
        }
      }
      Divider()
      Text("Filters this phone only.")
    } label: {
      HStack(spacing: NessaSpacing.xxs) {
        Text(label)
          .font(font)
          .foregroundStyle(MessagesStyle.foreground)
          .lineLimit(1)
          .truncationMode(.tail)
        NessaIcon(.chevronDown, size: TasksStyle.glyphSmall)
          .foregroundStyle(MessagesStyle.secondary)
      }
      .contentShape(Rectangle())
    }
    .menuIndicator(.hidden)
    .buttonStyle(.plain)
    .accessibilityLabel("Filter computers, \(label)")
  }
}

/// Mac/computer chooser chip placed first in a chip row: above the Home composer and in the
/// new-task sheet. Built on the design-system `NessaPropertyChip`; callers hide it when fewer
/// than 2 computers exist.
struct ComputerChooserChip: View {
  let computers: [Computer]
  let selected: Computer?
  /// Whether a computer may be picked; one that can't take the item is shown but disabled.
  var isEnabled: (Computer) -> Bool = { _ in true }
  let onChoose: (Computer) -> Void

  var body: some View {
    Menu {
      ForEach(computers) { computer in
        ComputerMenuRow(
          title: computer.label,
          symbol: computer.kind.symbolName,
          status: ComputerDisplay.nonConnectedStatus(computer.status),
          selected: selected?.gatewayID == computer.gatewayID
        ) {
          onChoose(computer)
        }
        .disabled(!isEnabled(computer))
      }
    } label: {
      NessaPropertyChip(
        selected?.label ?? "Choose…"
      ) {
        Image(systemName: selected?.kind.symbolName ?? ComputerKind.mac.symbolName)
          .font(TasksStyle.chip)
          .accessibilityHidden(true)
      } trailing: {
        NessaIcon(.chevronDown, size: TasksStyle.glyphSmall)
          .foregroundStyle(TasksStyle.crumbInk)
      }
    }
    .menuIndicator(.hidden)
    .buttonStyle(.plain)
    .accessibilityLabel(
      selected.map { "Computer, \($0.label)" } ?? "Choose computer"
    )
  }
}
