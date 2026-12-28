import Foundation

/// The pages this phone opened in a project. The computer lists only its own.
extension MessagesViewModel {
  func visitedPages(in project: String) -> [BrowserPageEntry] {
    BrowserPageEntry.saved(preferences.strings(forKey: Self.visitsKey(project)) ?? [])
  }

  func visited(_ address: String, title: String, in project: String) {
    let page = BrowserPageEntry(
      id: "phone:" + address, title: title, address: address, open: false,
      visitedAtMs: Date().timeIntervalSince1970 * 1000)
    let kept = [page] + visitedPages(in: project).filter { $0.address != address }
    preferences.save(kept.prefix(100).map(\.savedLine), forKey: Self.visitsKey(project))
  }

  private static func visitsKey(_ project: String) -> String { "nessa.browser.visits.\(project)" }
}
