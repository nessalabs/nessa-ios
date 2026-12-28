import Foundation

/// The pages this phone opened in a project of this computer. The computer lists only its own.
extension MessagesViewModel {
  func visitedPages(in project: String) -> [BrowserPageEntry] {
    visitsKey(project).map { BrowserPageEntry.saved(preferences.strings(forKey: $0) ?? []) } ?? []
  }

  func visited(_ address: String, title: String, in project: String) {
    guard let key = visitsKey(project) else { return }
    let page = BrowserPageEntry(
      id: "phone:" + address, title: title, address: address, open: false,
      visitedAtMs: Date().timeIntervalSince1970 * 1000)
    let kept = [page] + visitedPages(in: project).filter { $0.address != address }
    preferences.save(kept.prefix(100).map(\.savedLine), forKey: key)
  }

  /// Nil until the computer is known.
  private func visitsKey(_ project: String) -> String? {
    currentPreferenceScope.map { "\($0.visitsKey).\(project)" }
  }
}
