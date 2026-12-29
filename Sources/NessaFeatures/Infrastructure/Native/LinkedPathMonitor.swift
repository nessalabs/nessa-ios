import Foundation
import Network
import Synchronization

struct LinkedPathChanges<Path: Equatable> {
  private var previous: Path?

  mutating func changed(to path: Path) -> Bool {
    defer { previous = path }
    return previous.map { $0 != path } ?? false
  }
}

final class LinkedPathMonitor: Sendable {
  private let monitor = NWPathMonitor()
  private let samples = Mutex(LinkedPathChanges<NWPath>())

  init(changed: @escaping @Sendable () -> Void) {
    monitor.pathUpdateHandler = { [weak self] path in
      if self?.samples.withLock({ $0.changed(to: path) }) == true {
        changed()
      }
    }
    monitor.start(queue: DispatchQueue(label: "nessa.linked.path"))
  }

  func cancel() { monitor.cancel() }
  deinit { monitor.cancel() }
}
