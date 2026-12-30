import Foundation

/// What the sidebar of an opened iPhone Duo shows: the app's places, then every project.
struct WorkspaceSidebarValues: Equatable, Sendable {
  struct Project: Identifiable, Equatable, Sendable {
    let id: GatewayItemID
    let name: String
    /// Something in it waits for the person.
    let asks: Bool
  }
  struct Group: Identifiable, Equatable, Sendable {
    let id: String
    /// The computer's name, where projects of several are listed.
    let title: String?
    let projects: [Project]
  }
  /// A computer's chats that are in no project.
  struct Loose: Identifiable, Equatable, Sendable {
    let id: GatewayID
    /// The computer's name, where several are listed.
    let title: String?
  }
  /// Which row is lit.
  enum Place: Hashable, Sendable {
    case tab(NessaHomeTab)
    case project(GatewayItemID)
    case loose(GatewayID)
  }

  /// The tabs that stand as rows: projects are listed themselves.
  static let tabs: [NessaHomeTab] = [.today, .tasks, .artifacts]

  var questions = 0
  var groups: [Group] = []
  var loose: [Loose] = []
  var canStart = true
  var place: Place?

  /// The lit row: the open project, or the tab whose pages are shown.
  static func place(tab: NessaHomeTab, project: GatewayItem<NessaChannel>?) -> Place? {
    if let item = project {
      return item.value.channelId == NessaChannel.defaultID
        ? .loose(item.gateway) : .project(item.id)
    }
    return tab == .projects ? nil : .tab(tab)
  }
}

@MainActor struct WorkspaceSidebarActions {
  var open: (WorkspaceSidebarValues.Place) -> Void = { _ in }
  var newChat: () -> Void = {}
  var settings: () -> Void = {}
  /// Puts the sidebar away where it stands beside the columns; nil where it slides over them.
  var hide: (() -> Void)?
}
