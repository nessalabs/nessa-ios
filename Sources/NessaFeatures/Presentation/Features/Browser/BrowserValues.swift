import Foundation

/// Plain value representing one open or previously visited web page in ``BrowserPagesScreen``.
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

/// Plain values rendered by ``BrowserPagesScreen``.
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
    errorMessage: String? = nil,
    now: Date = .now
  ) -> BrowserScreenValues {
    let filtered = BrowserPages(entries, matching: query, now: now)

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
        // As old as it is, like every other list: a bare time says nothing about the day.
        let age = TodayValues.formatAge(
          updatedAtMs: entry.visitedAtMs, nowMs: now.timeIntervalSince1970 * 1000)
        return BrowserPageRowValue(
          id: entry.id,
          title: entry.title.isEmpty ? short : entry.title,
          address: entry.address,
          shortAddress: short,
          timeText: age,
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
