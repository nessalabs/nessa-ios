import Observation
import Foundation

/// Pairing with Macs the person's Nessa account lists, keeping every approved
/// Mac, choosing which one the session uses, and reading shared chats.
@Observable
@MainActor public final class DesktopLinkViewModel {
  /// Per-target pairing phase, keyed by `CloudMac.id` so several Macs can be
  /// approving at once.
  public private(set) var phases: [String: DesktopLinkPhase] = [:]
  /// The target currently shown in the pairing sheet, if any.
  public private(set) var activeTargetID: String?
  /// All approved Macs kept on this phone.
  public private(set) var linkedDesktops: [LinkedDesktop] = []
  /// The approved Mac the session currently uses.
  public private(set) var currentID: UUID?
  public private(set) var chats: [NessaConversation] = []
  /// The desktop whose chats are being read, if any.
  private var loadingDesktop: UUID?
  /// The desktop `chats` and `chatsError` belong to.
  public private(set) var loadedChatsDesktop: UUID?
  public private(set) var chatsError: String?
  @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]
  /// The attempt each target's task belongs to, so a superseded attempt never
  /// clears or overwrites a newer one.
  @ObservationIgnored private var attempts: [String: UUID] = [:]
  private let linking: DesktopLinking?
  private let preferences: (any ChatPreferences)?

  static let currentPreferenceKey = "nessa.desktop.current"

  /// `linkedDesktops` stands in for the paired Macs where nothing is kept, as
  /// in development; `load` reads the kept ones otherwise.
  public init(
    linking: DesktopLinking?,
    linkedDesktops: [LinkedDesktop] = [],
    preferences: (any ChatPreferences)? = nil
  ) {
    self.linking = linking
    self.linkedDesktops = linkedDesktops
    self.preferences = preferences
    reconcileCurrent(persist: false)
  }

  public var available: Bool { linking != nil }

  /// The approved Mac the session currently uses, or nil when none is kept.
  public var current: LinkedDesktop? {
    if let currentID, let match = linkedDesktops.first(where: { $0.id == currentID }) {
      return match
    }
    return linkedDesktops.first
  }

  /// Phase of the target currently shown in the pairing sheet.
  public var phase: DesktopLinkPhase {
    activeTargetID.flatMap { phases[$0] } ?? .idle
  }

  /// Phase of a specific pairing target (`CloudMac.id`).
  public func phase(for targetID: String) -> DesktopLinkPhase {
    phases[targetID] ?? .idle
  }

  /// Whether a specific target is in the middle of pairing/approval.
  public func busy(for targetID: String) -> Bool {
    Self.isBusy(phase(for: targetID))
  }

  /// Whether any pairing target is currently in flight.
  public var busy: Bool {
    phases.values.contains(where: Self.isBusy)
  }

  /// Chats are being read from `id`.
  public func chatsLoading(for id: UUID) -> Bool {
    loadingDesktop == id
  }

  /// Chats are being read from the current desktop.
  public var chatsLoading: Bool {
    loadingDesktop != nil && loadingDesktop == current?.id
  }

  public func load() async {
    guard let linking else { return }
    guard let loaded = try? await linking.linked() else { return }
    linkedDesktops = loaded
    reconcileCurrent(persist: true)
  }

  /// Switch the current Mac among already-approved Macs without approving again.
  public func select(_ id: UUID) {
    guard linkedDesktops.contains(where: { $0.id == id }) else { return }
    if currentID != id {
      currentID = id
      persistCurrent()
    }
  }

  /// Introduce this phone to `mac`, a Mac the Nessa account `cloud` lists,
  /// then wait for its owner as a code pairing does. Multiple targets can be
  /// approving concurrently.
  public func introduce(
    _ mac: CloudMac, deviceName: String, through cloud: any NessaCloudAccountPort
  ) {
    guard let linking else { return }
    activeTargetID = mac.id
    guard !busy(for: mac.id) else { return }
    phases[mac.id] = .introducing(mac.gateway)
    attempt(for: mac.id) { progress in
      try await linking.introduce(
        to: mac, deviceName: deviceName, through: cloud, progress: progress)
    }
  }

  /// Run one pairing to its end: keep the desktop it returns, or show why
  /// it stopped.
  private func attempt(
    for targetID: String,
    _ pairing: @escaping @Sendable (@escaping @Sendable (DesktopLinkPhase) async -> Void)
      async throws -> LinkedDesktop
  ) {
    let progress: @Sendable (DesktopLinkPhase) async -> Void = { [weak self] next in
      await self?.advance(targetID, to: next)
    }
    let attemptID = UUID()
    attempts[targetID] = attemptID
    tasks[targetID] = Task { [weak self] in
      do {
        let desktop = try await pairing(progress)
        guard let self else { return }
        let ours = self.attempts[targetID] == attemptID
        // Listed even when cancelled: the desktop saved it, so this phone
        // shows it. Only a pairing still wanted becomes the current Mac.
        self.recordLinked(desktop, makeCurrent: ours && !Task.isCancelled)
        guard ours else { return }
        self.tasks[targetID] = nil
        self.attempts[targetID] = nil
        guard !Task.isCancelled else { return }
        self.phases[targetID] = .linked(desktop)
      } catch {
        guard let self, self.attempts[targetID] == attemptID else { return }
        self.tasks[targetID] = nil
        self.attempts[targetID] = nil
        guard !Task.isCancelled else { return }
        self.phases[targetID] = .failed(DesktopLinking.failure(error))
      }
    }
  }

  private func advance(_ targetID: String, to next: DesktopLinkPhase) {
    guard !Task.isCancelled else { return }
    phases[targetID] = next
  }

  private func recordLinked(_ desktop: LinkedDesktop, makeCurrent: Bool) {
    if let key = desktop.nativeKey, !key.isEmpty {
      linkedDesktops.removeAll { $0.id == desktop.id || $0.nativeKey == key }
    } else {
      linkedDesktops.removeAll { $0.id == desktop.id }
    }
    linkedDesktops.append(desktop)
    if makeCurrent || currentID == nil || !linkedDesktops.contains(where: { $0.id == currentID }) {
      currentID = desktop.id
      persistCurrent()
    }
    if loadedChatsDesktop != desktop.id {
      chats = []
      chatsError = nil
      loadedChatsDesktop = nil
    }
  }

  /// Cancel and clear one pairing target without disturbing other targets.
  public func reset(for targetID: String) {
    tasks.removeValue(forKey: targetID)?.cancel()
    attempts.removeValue(forKey: targetID)
    phases.removeValue(forKey: targetID)
    if activeTargetID == targetID { activeTargetID = nil }
  }

  /// Back to the start; all pairings in flight are abandoned on this phone.
  public func reset() {
    for task in tasks.values { task.cancel() }
    tasks.removeAll()
    attempts.removeAll()
    phases.removeAll()
    activeTargetID = nil
  }

  /// Forget one approved Mac. Other approved Macs stay intact.
  public func unlink(id: UUID) async {
    guard let linking else { return }
    do {
      try await linking.unlink(id: id)
      linkedDesktops.removeAll { $0.id == id }
      if loadedChatsDesktop == id {
        chats = []
        chatsError = nil
        loadedChatsDesktop = nil
      }
      for (target, phase) in phases {
        if case .linked(let desktop) = phase, desktop.id == id {
          phases.removeValue(forKey: target)
        }
      }
      reconcileCurrent(persist: true)
    } catch {
      do {
        linkedDesktops = try await linking.linked()
        reconcileCurrent(persist: true)
      } catch {}
      chatsError = Self.sentence(.storage)
    }
  }

  public func refreshChats(for id: UUID) async {
    guard let linking, let target = linkedDesktops.first(where: { $0.id == id }),
      loadingDesktop != target.id
    else { return }
    if loadedChatsDesktop != target.id {
      chats = []
      chatsError = nil
      loadedChatsDesktop = target.id
    }
    loadingDesktop = target.id
    defer { if loadingDesktop == target.id { loadingDesktop = nil } }
    do {
      let read = try await linking.chats(of: target)
      guard loadingDesktop == target.id, loadedChatsDesktop == target.id,
        linkedDesktops.contains(where: { $0.id == target.id })
      else { return }
      chats = read
      chatsError = nil
    } catch {
      guard loadingDesktop == target.id, loadedChatsDesktop == target.id,
        linkedDesktops.contains(where: { $0.id == target.id })
      else { return }
      chatsError = Self.sentence(DesktopLinking.failure(error))
    }
  }

  public func refreshChats() async {
    guard let id = current?.id else { return }
    await refreshChats(for: id)
  }

  public func transcript(_ conversation: String, for id: UUID) async throws -> NessaConversationView {
    guard let linking, let target = linkedDesktops.first(where: { $0.id == id }) else {
      throw DesktopLinkFailure.other("not linked")
    }
    return try await linking.transcript(conversation, of: target)
  }

  public func transcript(_ conversation: String) async throws -> NessaConversationView {
    guard let id = current?.id else { throw DesktopLinkFailure.other("not linked") }
    return try await transcript(conversation, for: id)
  }

  private func reconcileCurrent(persist: Bool) {
    if let currentID, linkedDesktops.contains(where: { $0.id == currentID }) {
      if persist { persistCurrent() }
      return
    }
    if let saved = preferences?.strings(forKey: Self.currentPreferenceKey)?.first
      .flatMap(UUID.init(uuidString:)),
      linkedDesktops.contains(where: { $0.id == saved })
    {
      currentID = saved
      return
    }
    currentID = linkedDesktops.first?.id
    if persist { persistCurrent() }
  }

  private func persistCurrent() {
    guard let preferences else { return }
    if let currentID {
      preferences.save([currentID.uuidString], forKey: Self.currentPreferenceKey)
    } else {
      preferences.remove(forKey: Self.currentPreferenceKey)
    }
  }

  private static func isBusy(_ phase: DesktopLinkPhase) -> Bool {
    switch phase {
    case .finding, .enrolling, .approving, .introducing, .confirming: return true
    default: return false
    }
  }

  /// What a failure says to the person.
  public static func sentence(_ failure: DesktopLinkFailure) -> String {
    switch failure {
    case .noDesktop:
      return "No desktop found on this network. Turn on Native linking in Nessa on your Mac."
    case .wrongCode: return "That code didn't work. Check it and try again."
    case .versionsDiffer: return DesktopLinkFailure.versionsDifferSentence
    case .expired: return "That code expired. Make a new one on your Mac."
    case .denied: return "Your Mac declined this phone."
    case .cancelled: return "The code was cancelled on your Mac."
    case .away: return "Your Mac is asleep or offline."
    case .unreachable: return "Couldn't reach your Mac right now."
    case .storage: return "This phone couldn't save the pairing."
    case .introductionRefused(let refusal): return sentence(refusal)
    case .signedOut: return "Your Nessa sign-in has ended. Sign in again to connect."
    case .cloudUnavailable: return NessaCloudViewModel.sentence(.unreachable)
    case .clockOff: return NessaCloudViewModel.sentence(.clockOff)
    case .other: return "Pairing stopped. Try again."
    }
  }

  static func sentence(_ refusal: IntroductionRefusal) -> String {
    switch refusal {
    case .notThisAccount: return "This Mac is signed in to a different Nessa account."
    case .busy: return "Your Mac is already reviewing a phone. Try again in a few minutes."
    case .recentlyDeclined: return "Your Mac declined this phone. Try again later."
    case .unavailable, .invalid: return "Your Mac couldn't take the request right now."
    }
  }
}
