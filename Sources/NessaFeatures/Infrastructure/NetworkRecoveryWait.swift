import Foundation
import Network

/// Waits out a reconnection backoff delay, waking early if the device's
/// network path transitions back to `.satisfied` so reconnects recover
/// promptly when Wi-Fi or cellular returns.
public struct SystemRecoveryWait: RecoveryWaiting {
  public init() {}

  public func wait(for duration: Duration) async throws {
    try Task.checkCancellation()
    let monitor = NWPathMonitor()
    let queue = DispatchQueue(label: "nessa.recovery.path")
    let gate = WaitGate()

    try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
        let finish: @Sendable (Result<Void, Error>) -> Void = { result in
          guard gate.claim() else { return }
          monitor.cancel()
          continuation.resume(with: result)
        }

        monitor.pathUpdateHandler = { path in
          if gate.recordPath(satisfied: path.status == .satisfied) {
            // Network came back while waiting: retry immediately instead of
            // sitting through the rest of the backoff window.
            finish(.success(()))
          }
        }
        monitor.start(queue: queue)

        let timerTask = Task {
          do {
            try await Task.sleep(for: duration)
            finish(.success(()))
          } catch {
            finish(.failure(error))
          }
        }
        gate.bind(timerTask)
      }
    } onCancel: {
      monitor.cancel()
      gate.cancel()
    }
  }
}

private final class WaitGate: @unchecked Sendable {
  private let lock = NSLock()
  private var finished = false
  /// The wait was cancelled, possibly before its timer existed: a timer bound later is
  /// cancelled at once, so a cancelled wait never sits out the whole delay.
  private var cancelled = false
  private var sawUnsatisfied = false
  private var timer: Task<Void, Never>?

  /// Returns `true` when the path transitions from unsatisfied back to satisfied.
  func recordPath(satisfied: Bool) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    if !satisfied {
      sawUnsatisfied = true
      return false
    }
    return sawUnsatisfied
  }

  func bind(_ task: Task<Void, Never>) {
    lock.lock()
    if finished || cancelled {
      lock.unlock()
      task.cancel()
      return
    }
    timer = task
    lock.unlock()
  }

  func claim() -> Bool {
    lock.lock()
    defer { lock.unlock() }
    if finished { return false }
    finished = true
    let task = timer
    timer = nil
    task?.cancel()
    return true
  }

  func cancel() {
    lock.lock()
    cancelled = true
    let task = timer
    timer = nil
    lock.unlock()
    task?.cancel()
  }
}
