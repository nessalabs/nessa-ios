import Observation
import Foundation

/// Pairing with a Mac the person's Nessa account lists, and reading the chats
/// it shares.
@Observable
@MainActor public final class DesktopLinkViewModel {
  public private(set) var phase: DesktopLinkPhase = .idle
  public private(set) var linked: LinkedDesktop?
  public private(set) var chats: [NessaConversation] = []
  /// The desktop whose chats are being read, if any.
  private var loadingDesktop: UUID?
  public private(set) var chatsError: String?
  @ObservationIgnored private var task: Task<Void, Never>?
  private let linking: DesktopLinking?

  /// `linked` stands in for the paired Mac where nothing is kept, as in
  /// development; `load` reads the kept one otherwise.
  public init(linking: DesktopLinking?, linked: LinkedDesktop? = nil) {
    self.linking = linking
    self.linked = linked
  }

  public var available: Bool { linking != nil }
  /// Chats are being read from the linked desktop.
  public var chatsLoading: Bool { loadingDesktop != nil && loadingDesktop == linked?.id }
  public var busy: Bool {
    switch phase {
    case .finding, .enrolling, .approving, .introducing, .confirming: return true
    default: return false
    }
  }

  public func load() async {
    guard let linking else { return }
    linked = try? await linking.linked()
  }

  /// Introduce this phone to `mac`, a Mac the Nessa account `cloud` lists,
  /// then wait for its owner as a code pairing does.
  public func introduce(
    _ mac: CloudMac, deviceName: String, through cloud: any NessaCloudAccountPort
  ) {
    guard let linking, !busy else { return }
    phase = .introducing(mac.gateway)
    attempt { progress in
      try await linking.introduce(
        to: mac, deviceName: deviceName, through: cloud, progress: progress)
    }
  }

  /// Run one pairing to its end: keep the desktop it returns, or show why
  /// it stopped. `reset` makes its answer land nowhere but `linked`.
  private func attempt(
    _ pairing: @escaping @Sendable (@escaping @Sendable (DesktopLinkPhase) async -> Void)
      async throws -> LinkedDesktop
  ) {
    let progress: @Sendable (DesktopLinkPhase) async -> Void = { [weak self] next in
      await self?.advance(to: next)
    }
    task = Task { [weak self] in
      do {
        let desktop = try await pairing(progress)
        guard let self else { return }
        // Kept even when cancelled: the desktop saved it, so this phone shows it.
        if self.linked?.id != desktop.id {
          self.chats = []
          self.chatsError = nil
        }
        self.linked = desktop
        guard !Task.isCancelled else { return }
        self.phase = .linked(desktop)
      } catch {
        guard let self, !Task.isCancelled else { return }
        self.phase = .failed(DesktopLinking.failure(error))
      }
    }
  }

  private func advance(to next: DesktopLinkPhase) {
    guard !Task.isCancelled else { return }
    phase = next
  }

  /// Back to the start; a pairing in flight is abandoned on this phone.
  public func reset() {
    task?.cancel()
    task = nil
    phase = .idle
  }

  public func unlink() async {
    guard let linking else { return }
    do {
      try await linking.unlink()
      linked = nil
      chats = []
      chatsError = nil
      phase = .idle
    } catch {
      do { linked = try await linking.linked() } catch {}
      chatsError = Self.sentence(.storage)
    }
  }

  public func refreshChats() async {
    guard let linking, let linked, loadingDesktop != linked.id else { return }
    loadingDesktop = linked.id
    defer { if loadingDesktop == linked.id { loadingDesktop = nil } }
    do {
      let read = try await linking.chats(of: linked)
      // Forgotten or replaced while reading: what was read is not this desktop's.
      guard self.linked?.id == linked.id else { return }
      chats = read
      chatsError = nil
    } catch {
      guard self.linked?.id == linked.id else { return }
      chatsError = Self.sentence(DesktopLinking.failure(error))
    }
  }

  public func transcript(_ conversation: String) async throws -> NessaConversationView {
    guard let linking, let linked else { throw DesktopLinkFailure.other("not linked") }
    return try await linking.transcript(conversation, of: linked)
  }

  /// What a failure says to the person.
  public static func sentence(_ failure: DesktopLinkFailure) -> String {
    switch failure {
    case .noDesktop:
      return "No desktop found on this network. Turn on Native linking in Nessa on your Mac."
    case .wrongCode: return "That code didn't work. Check it and try again."
    case .expired: return "That code expired. Make a new one on your Mac."
    case .denied: return "Your Mac declined this phone."
    case .cancelled: return "The code was cancelled on your Mac."
    case .away: return "Your Mac is asleep or offline."
    case .unreachable: return "Couldn't reach your Mac right now."
    case .storage: return "This phone couldn't save the pairing."
    case .introductionRefused(let refusal): return sentence(refusal)
    case .signedOut: return "Your Nessa sign-in has ended. Sign in again to connect."
    case .cloudUnavailable: return "Couldn't reach Nessa right now. Try again in a moment."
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
