import NessaDesignSystem
import Observation

/// How long the link to the computer has been missing, for every screen that speaks of it. Most
/// links come back within moments, as when the app opens, and nothing is said about those.
@MainActor @Observable final class LinkWait {
  enum Stage { case brief, noticed, long }
  private(set) var stage = Stage.brief
  @ObservationIgnored private var clock: Task<Void, Never>?
  @ObservationIgnored private let notice: Duration
  @ObservationIgnored private let patience: Duration

  init(
    notice: Duration = .seconds(MessagesStyle.reconnectNotice),
    patience: Duration = .seconds(MessagesStyle.reconnectPatience)
  ) {
    self.notice = notice
    self.patience = patience
  }
  deinit { clock?.cancel() }

  func begin() {
    end()
    clock = Task { [weak self, notice, patience] in
      try? await Task.sleep(for: notice)
      guard !Task.isCancelled else { return }
      self?.stage = .noticed
      try? await Task.sleep(for: patience - notice)
      guard !Task.isCancelled else { return }
      self?.stage = .long
    }
  }

  func end() {
    clock?.cancel()
    clock = nil
    if stage != .brief { stage = .brief }
  }
}
