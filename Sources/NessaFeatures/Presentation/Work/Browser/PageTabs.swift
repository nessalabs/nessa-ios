import Foundation
import Observation

/// The tabs of one browser, each named by the address it was opened with; "" is a new one.
struct PageTabList: Equatable {
  /// More pages than this are not kept running at once.
  static let kept = 6
  private(set) var addresses: [String] = []
  /// The same ones, the least recently shown first.
  private var shown: [String] = []

  /// Puts `address` in front, in a tab of its own when it has none. Returns the tab given up
  /// for it, if any.
  mutating func show(_ address: String) -> String? {
    shown.removeAll { $0 == address }
    shown.append(address)
    guard !addresses.contains(address) else { return nil }
    addresses.append(address)
    guard addresses.count > Self.kept, let oldest = shown.first else { return nil }
    remove(oldest)
    return oldest
  }

  /// Returns the tab to show instead: the one after it, else the one before.
  mutating func close(_ address: String) -> String? {
    guard let index = addresses.firstIndex(of: address) else { return addresses.last }
    remove(address)
    return addresses.isEmpty ? nil : addresses[min(index, addresses.count - 1)]
  }

  /// The tab at `address` went on to `next`, which has no tab yet.
  mutating func move(_ address: String, to next: String) {
    guard !addresses.contains(next) else { return }
    addresses = addresses.map { $0 == address ? next : $0 }
    shown = shown.map { $0 == address ? next : $0 }
  }

  private mutating func remove(_ address: String) {
    addresses.removeAll { $0 == address }
    shown.removeAll { $0 == address }
  }
}

/// The pages open in one project's browser. They keep running while another place is shown, so
/// coming back finds them as they were left.
@MainActor @Observable final class PageTabs {
  private struct Key: Hashable {
    let gateway: GatewayID
    let project: String
  }
  private static var held: [Key: PageTabs] = [:]

  static func of(_ project: String, on gateway: GatewayID) -> PageTabs {
    let key = Key(gateway: gateway, project: project)
    if let tabs = held[key] { return tabs }
    let tabs = PageTabs()
    held[key] = tabs
    return tabs
  }

  /// Every open page hears of it, also those not on screen: the system closes this phone's own
  /// servers while the app is away.
  static func moved(toBackground background: Bool) async {
    for tabs in held.values {
      for page in tabs.pages.values { await page.moved(toBackground: background) }
    }
  }

  static func drop(_ gateways: Set<GatewayID>) {
    held = held.filter { !gateways.contains($0.key.gateway) }
  }

  /// Ends the pages gone back from where no strip of tabs could close them.
  static func left(_ old: [NessaRoute], for new: [NessaRoute]) {
    for case .place(.page(let project, let address), let gateway) in Set(old).subtracting(new) {
      _ = held[Key(gateway: gateway, project: project)]?.close(address)
    }
  }

  private(set) var list = PageTabList()
  private var pages: [String: PageModel] = [:]

  func page(at address: String) -> PageModel? { pages[address] }

  func show(_ page: PageModel, at address: String) {
    pages[address] = page
    if let gone = list.show(address) { end(gone) }
  }

  func close(_ address: String) -> String? {
    end(address)
    return list.close(address)
  }

  func move(_ address: String, to next: String) {
    guard pages[next] == nil, let page = pages.removeValue(forKey: address) else { return }
    pages[next] = page
    list.move(address, to: next)
  }

  private func end(_ address: String) {
    pages[address]?.stop()
    pages[address] = nil
  }
}
