import Foundation
import Testing

@testable import NessaFeatures

@MainActor private final class Gauge {
  var inFlight = 0
  var peak = 0
  var started: [Int] = []
  var done: [Int] = []
}

@MainActor private func settle(_ queue: BoundedReadQueue<Int>) async {
  for _ in 0..<400 where queue.busy { try? await Task.sleep(for: .milliseconds(5)) }
}

@MainActor private func gaugedQueue(_ gauge: Gauge, width: Int) -> BoundedReadQueue<Int> {
  BoundedReadQueue(width: width) { item in
    gauge.started.append(item)
    gauge.inFlight += 1
    gauge.peak = max(gauge.peak, gauge.inFlight)
    try? await Task.sleep(for: .milliseconds(5))
    gauge.inFlight -= 1
    gauge.done.append(item)
  }
}

@Test @MainActor func readingAProjectsChatsKeepsFewInFlightAndReadsEachOnce() async {
  let gauge = Gauge()
  let queue = gaugedQueue(gauge, width: 4)
  queue.enqueue(Array(0..<20))
  // Asked again while queued or in flight: still read once.
  queue.enqueue([0, 1, 19])
  await settle(queue)
  #expect(!queue.busy)
  #expect(gauge.peak == 4)
  #expect(gauge.done.sorted() == Array(0..<20))
  #expect(gauge.started.count == 20)
}

@Test @MainActor func pausingStartsNothingNewUntilResumed() async {
  let gauge = Gauge()
  let queue = gaugedQueue(gauge, width: 2)
  queue.enqueue(Array(0..<10))
  queue.pause()
  for _ in 0..<400 where gauge.done.count < 2 { try? await Task.sleep(for: .milliseconds(5)) }
  try? await Task.sleep(for: .milliseconds(60))
  // What was in flight finished; nothing after it started.
  #expect(gauge.started.count == 2)
  #expect(gauge.done.count == 2)
  #expect(queue.queued.count == 8)
  queue.resume()
  await settle(queue)
  #expect(gauge.done.sorted() == Array(0..<10))
}
