import Foundation

/// Takes alerts away one call after another, away from the main thread. A phone that was just
/// turned on can take most of a minute to answer such a call, and the app must not stand still
/// for it.
final class AlertClearing: Sendable {
  private let queue = DispatchQueue(label: "nessa.alerts.clearing", qos: .userInitiated)
  private let remove: @Sendable ([String]) -> Void

  init(remove: @escaping @Sendable ([String]) -> Void) { self.remove = remove }

  func clear(_ ids: [String]) {
    guard !ids.isEmpty else { return }
    queue.async { [remove] in remove(ids) }
  }

  /// Returns once everything asked for so far is gone, so an alert posted next stays.
  func settled() async {
    await withCheckedContinuation { done in queue.async { done.resume() } }
  }
}
