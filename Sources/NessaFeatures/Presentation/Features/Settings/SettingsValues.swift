import Foundation
import NessaDesignSystem

/// The six supported Settings sections on iPhone and Duo.
/// Desktop-only pages without backing iOS behavior are intentionally omitted.
enum SettingsPlace: String, CaseIterable, Identifiable, Hashable, Sendable {
  case account
  case devices
  case alerts
  case appearance
  case archivedChats
  case about

  var id: String { rawValue }

  var title: String {
    switch self {
    case .account: "Account"
    case .devices: "Devices"
    case .alerts: "Alerts"
    case .appearance: "Appearance"
    case .archivedChats: "Archived chats"
    case .about: "About"
    }
  }

  var icon: NessaIconName {
    switch self {
    case .account: .person
    case .devices: .laptop
    case .alerts: .decisions
    case .appearance: .layers
    case .archivedChats: .folder
    case .about: .details
    }
  }
}

/// Plain value describing one row in ``SettingsScreen``.
struct SettingsRowValue: Identifiable, Equatable, Sendable {
  let section: SettingsPlace
  let title: String
  let detail: String?
  let trailingText: String?
  let icon: NessaIconName
  let isSelected: Bool

  var id: SettingsPlace { section }
}

/// Plain values rendered by ``SettingsScreen``.
struct SettingsOverviewValue: Equatable, Sendable {
  let rows: [SettingsRowValue]
  let selectedSection: SettingsPlace?

  static func build(
    accountSummary: String?,
    devicesSummary: String?,
    alertsSummary: String?,
    appearance: NessaAppearance,
    archivedCount: Int,
    selectedSection: SettingsPlace?
  ) -> SettingsOverviewValue {
    let archivedTrailing = archivedCount > 0 ? "\(archivedCount)" : nil
    let rows: [SettingsRowValue] = SettingsPlace.allCases.map { section in
      let detail: String?
      let trailing: String?
      switch section {
      case .account:
        detail = accountSummary
        trailing = nil
      case .devices:
        detail = devicesSummary
        trailing = nil
      case .alerts:
        detail = alertsSummary
        trailing = nil
      case .appearance:
        detail = nil
        trailing = appearance.title
      case .archivedChats:
        detail = nil
        trailing = archivedTrailing
      case .about:
        detail = nil
        trailing = nil
      }
      return SettingsRowValue(
        section: section,
        title: section.title,
        detail: detail,
        trailingText: trailing,
        icon: section.icon,
        isSelected: selectedSection == section
      )
    }
    return SettingsOverviewValue(rows: rows, selectedSection: selectedSection)
  }
}

extension SettingsPlace {
  /// The page a route shows under Settings, or nil for a page further in.
  init?(route: NessaRoute?) {
    switch route {
    case .account: self = .account
    case .devices: self = .devices
    case .alerts: self = .alerts
    case .appearance: self = .appearance
    case .archived: self = .archivedChats
    case .about: self = .about
    default: return nil
    }
  }

  func route(gateway: GatewayID) -> NessaRoute {
    switch self {
    case .account: .account
    case .devices: .devices
    case .alerts: .alerts
    case .appearance: .appearance
    case .archivedChats: .archived(gateway)
    case .about: .about
    }
  }
}
