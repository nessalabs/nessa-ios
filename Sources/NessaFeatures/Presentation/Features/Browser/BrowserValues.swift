import Foundation

/// Plain value representing one open or previously visited web page in ``NessaBrowserScreen``.
public struct BrowserPageRowValue: Identifiable, Equatable, Sendable {
  public let id: String
  public let title: String
  public let address: String
  public let shortAddress: String
  public let timeText: String?
  public let isOpenOnComputer: Bool

  public init(
    id: String,
    title: String,
    address: String,
    shortAddress: String,
    timeText: String? = nil,
    isOpenOnComputer: Bool
  ) {
    self.id = id
    self.title = title
    self.address = address
    self.shortAddress = shortAddress
    self.timeText = timeText
    self.isOpenOnComputer = isOpenOnComputer
  }
}

/// Plain value representing one open tab in the multi-tab browser view.
public struct BrowserTabValue: Identifiable, Equatable, Sendable {
  public let id: String
  public var title: String
  public var address: String
  public var canGoBack: Bool
  public var canGoForward: Bool
  public var isLoading: Bool

  public init(
    id: String,
    title: String,
    address: String,
    canGoBack: Bool = false,
    canGoForward: Bool = false,
    isLoading: Bool = false
  ) {
    self.id = id
    self.title = title
    self.address = address
    self.canGoBack = canGoBack
    self.canGoForward = canGoForward
    self.isLoading = isLoading
  }
}

/// Pure multi-tab and full-screen expansion state machine for the Browser feature.
public struct BrowserTabsState: Equatable, Sendable {
  public private(set) var tabs: [BrowserTabValue]
  public private(set) var activeTabID: String?
  public private(set) var isExpanded: Bool

  public init(
    tabs: [BrowserTabValue] = [],
    activeTabID: String? = nil,
    isExpanded: Bool = false
  ) {
    self.tabs = tabs
    self.activeTabID = activeTabID ?? tabs.first?.id
    self.isExpanded = self.activeTabID != nil ? isExpanded : false
  }

  public var activeTab: BrowserTabValue? {
    guard let activeTabID else { return nil }
    return tabs.first { $0.id == activeTabID }
  }

  /// Opens `address` in a new tab (or focuses an already-open tab with the same address).
  @discardableResult
  public mutating func open(address: String, title: String? = nil, id: String? = nil) -> BrowserTabValue {
    let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
    if let existing = tabs.first(where: { $0.address == trimmed }) {
      activeTabID = existing.id
      return existing
    }
    let resolvedTitle = (title?.isEmpty == false ? title : nil) ?? BrowserAddress.short(trimmed)
    let tab = BrowserTabValue(
      id: id ?? "tab-\(tabs.count + 1)-\(trimmed)",
      title: resolvedTitle,
      address: trimmed
    )
    tabs.append(tab)
    activeTabID = tab.id
    return tab
  }

  public mutating func select(_ id: String) {
    guard tabs.contains(where: { $0.id == id }) else { return }
    activeTabID = id
  }

  public mutating func close(_ id: String) {
    guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
    tabs.remove(at: index)
    if activeTabID == id {
      if tabs.isEmpty {
        activeTabID = nil
        isExpanded = false
      } else {
        let nextIndex = min(index, tabs.count - 1)
        activeTabID = tabs[nextIndex].id
      }
    }
  }

  public mutating func setExpanded(_ expanded: Bool) {
    isExpanded = expanded && activeTabID != nil
  }

  public mutating func updateActiveTab(
    title: String? = nil,
    address: String? = nil,
    canGoBack: Bool? = nil,
    canGoForward: Bool? = nil,
    isLoading: Bool? = nil
  ) {
    guard let activeTabID, let index = tabs.firstIndex(where: { $0.id == activeTabID }) else { return }
    if let title, !title.isEmpty { tabs[index].title = title }
    if let address, !address.isEmpty { tabs[index].address = address }
    if let canGoBack { tabs[index].canGoBack = canGoBack }
    if let canGoForward { tabs[index].canGoForward = canGoForward }
    if let isLoading { tabs[index].isLoading = isLoading }
  }
}

/// Plain values rendered by ``NessaBrowserScreen``.
public struct BrowserScreenValues: Equatable, Sendable {
  public let openPages: [BrowserPageRowValue]
  public let visitedPages: [BrowserPageRowValue]
  public let selectedAddress: String?
  public let isLoading: Bool
  public let errorMessage: String?

  public init(
    openPages: [BrowserPageRowValue] = [],
    visitedPages: [BrowserPageRowValue] = [],
    selectedAddress: String? = nil,
    isLoading: Bool = false,
    errorMessage: String? = nil
  ) {
    self.openPages = openPages
    self.visitedPages = visitedPages
    self.selectedAddress = selectedAddress
    self.isLoading = isLoading
    self.errorMessage = errorMessage
  }

  public var isEmpty: Bool {
    openPages.isEmpty && visitedPages.isEmpty
  }

  public static func build(
    from entries: [BrowserPageEntry],
    matching query: String = "",
    selectedAddress: String? = nil,
    isLoading: Bool = false,
    errorMessage: String? = nil
  ) -> BrowserScreenValues {
    let filtered = BrowserPages(entries, matching: query)

    let openRows = filtered.open.map { entry in
      let short = BrowserAddress.short(entry.address)
      return BrowserPageRowValue(
        id: entry.id,
        title: entry.title.isEmpty ? short : entry.title,
        address: entry.address,
        shortAddress: short,
        isOpenOnComputer: true
      )
    }

    let visitedRows = filtered.visits.flatMap { group in
      group.pages.map { entry in
        let short = BrowserAddress.short(entry.address)
        let time = Date(timeIntervalSince1970: entry.visitedAtMs / 1000)
          .formatted(date: .omitted, time: .shortened)
        return BrowserPageRowValue(
          id: entry.id,
          title: entry.title.isEmpty ? short : entry.title,
          address: entry.address,
          shortAddress: short,
          timeText: time,
          isOpenOnComputer: false
        )
      }
    }

    return BrowserScreenValues(
      openPages: openRows,
      visitedPages: visitedRows,
      selectedAddress: selectedAddress,
      isLoading: isLoading,
      errorMessage: errorMessage
    )
  }
}
