import Foundation
import Testing

@testable import NessaFeatures

@Test @MainActor func clearingAlertsNeverHoldsUpTheScreen() async {
  let asked = Asked()
  let slow = DispatchSemaphore(value: 0)
  let clearing = AlertClearing { ids in
    asked.add(ids, onMain: Thread.isMainThread)
    slow.wait()
  }

  clearing.clear([])
  clearing.clear(["first"])
  clearing.clear(["second"])
  // The first call is still unanswered here, and nothing waited for it.
  slow.signal()
  slow.signal()
  await clearing.settled()

  #expect(asked.calls == [["first"], ["second"]])
  #expect(!asked.onMain)
}

private final class Asked: @unchecked Sendable {
  private let lock = NSLock()
  private var all: [[String]] = []
  private var main = false
  var calls: [[String]] { lock.withLock { all } }
  var onMain: Bool { lock.withLock { main } }
  func add(_ ids: [String], onMain: Bool) {
    lock.withLock {
      all.append(ids)
      main = main || onMain
    }
  }
}
