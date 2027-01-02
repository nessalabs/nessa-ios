import Foundation
import Testing

@testable import NessaFeatures

@Test @MainActor func clearingAlertsNeverHoldsUpTheScreen() async {
  let asked = Asked()
  let first = DispatchSemaphore(value: 0)
  let clearing = AlertClearing { ids in
    // Gives up after ten seconds, so a mistake fails here and doesn't hang.
    if ids == ["first"] { _ = first.wait(timeout: .now() + 10) }
    asked.add(ids, onMain: Thread.isMainThread)
  }

  clearing.clear([])
  clearing.clear(["first"])
  clearing.clear(["second"])
  let settled = Task {
    await clearing.settled()
    asked.add(["settled"], onMain: false)
  }
  try? await Task.sleep(for: .milliseconds(50))
  // The phone still hasn't answered the first call: nothing overtook it, and the main thread
  // went on.
  #expect(asked.calls.isEmpty)
  first.signal()
  await settled.value

  #expect(asked.calls == [["first"], ["second"], ["settled"]])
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
