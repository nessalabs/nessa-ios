import Foundation

/// Scope key for per-gateway local preferences (pins, reactions, replies,
/// agent threads, conversation identities, unread, and muted).
///
/// Relay-only Macs have an empty address, so scoping by `address:instance`
/// caused every relay-only Mac to share the same `:<instance>` bucket.
/// Preferences now key by `"gw:<gatewayID>"` once the gateway's stable
/// identity is known, falling back to `"linked-desktop:<uuid>"` before the
/// first handshake, and keeping `"<address>:<instance>"` for plain address
/// connections.
public struct GatewayPreferenceScope: Equatable, Hashable, Sendable {
  public let rawValue: String
  public let gatewayID: String?

  private init(rawValue: String, gatewayID: String? = nil) {
    self.rawValue = rawValue
    self.gatewayID = gatewayID
  }

  public static func gateway(_ gatewayID: String) -> GatewayPreferenceScope {
    GatewayPreferenceScope(rawValue: "gw:" + gatewayID, gatewayID: gatewayID)
  }

  public static func linkedDesktop(_ id: UUID) -> GatewayPreferenceScope {
    GatewayPreferenceScope(rawValue: "linked-desktop:" + id.uuidString.lowercased())
  }

  public static func legacy(address: String, instance: String) -> GatewayPreferenceScope {
    GatewayPreferenceScope(rawValue: address + ":" + instance)
  }

  public static func resolve(
    gatewayID: String?,
    linkedDesktopID: UUID?,
    address: String,
    instance: String
  ) -> GatewayPreferenceScope {
    if let gatewayID, !gatewayID.isEmpty {
      return .gateway(gatewayID)
    }
    if let linkedDesktopID {
      return .linkedDesktop(linkedDesktopID)
    }
    return .legacy(address: address, instance: instance)
  }

  public var pinKey: String { "nessa.pinnedChats." + rawValue }
  public var pinnedProjectsKey: String { "nessa.pinnedProjects." + rawValue }
  public var threadKey: String { "nessa.agentThreads." + rawValue }
  public var identityKey: String { "nessa.conversationAgents." + rawValue }
  public var reactionKey: String { "nessa.reactions." + rawValue }
  public var replyKey: String { "nessa.replies." + rawValue }
  /// Unsent messages, by chat.
  public var draftKey: String { "nessa.drafts." + rawValue }
  /// How chats were last started, by project.
  public var startKey: String { "nessa.workStart." + rawValue }
  /// The pages this phone opened, by project.
  public var visitsKey: String { "nessa.browser.visits." + rawValue }
  public var statusKey: String { "nessa.status." + rawValue }
  public var unreadKey: String { statusKey + ".unread" }
  public var mutedKey: String { statusKey + ".muted" }

  /// Marker key recording that the one-time migration from the legacy
  /// `address:instance` bucket into `gw:<gatewayID>` has completed.
  public static func migrationMarkerKey(forGatewayID gatewayID: String) -> String {
    "nessa.preferences.migrated.gw:" + gatewayID
  }

  /// One-time, idempotent migration from the legacy `address:instance` bucket
  /// into `gw:<gatewayID>`. Copies all preference buckets (pins, threads,
  /// identities, reactions, replies, drafts, unread, muted) without overwriting any
  /// values already stored under `gw:<gatewayID>`, removes the legacy keys when
  /// `deleteLegacy` is true (pass `false` when a saved plain-address connection
  /// still uses the same `address:instance` bucket), and writes a marker so
  /// subsequent calls are no-ops.
  @MainActor
  public static func migrateLegacyBucket(
    address: String,
    instance: String,
    toGatewayID gatewayID: String,
    in preferences: any ChatPreferences,
    deleteLegacy: Bool = true
  ) {
    guard !gatewayID.isEmpty else { return }
    let markerKey = migrationMarkerKey(forGatewayID: gatewayID)
    guard preferences.strings(forKey: markerKey) == nil else { return }

    let legacy = GatewayPreferenceScope.legacy(address: address, instance: instance)
    let target = GatewayPreferenceScope.gateway(gatewayID)

    let arrayPairs: [(String, String)] = [
      (legacy.pinKey, target.pinKey),
      (legacy.pinnedProjectsKey, target.pinnedProjectsKey),
      (legacy.unreadKey, target.unreadKey),
      (legacy.mutedKey, target.mutedKey),
    ]
    for (sourceKey, targetKey) in arrayPairs {
      if let value = preferences.strings(forKey: sourceKey),
        preferences.strings(forKey: targetKey) == nil
      {
        preferences.save(value, forKey: targetKey)
      }
      if deleteLegacy {
        preferences.remove(forKey: sourceKey)
      }
    }

    let mappingPairs: [(String, String)] = [
      (legacy.threadKey, target.threadKey),
      (legacy.identityKey, target.identityKey),
      (legacy.reactionKey, target.reactionKey),
      (legacy.replyKey, target.replyKey),
      (legacy.draftKey, target.draftKey),
    ]
    for (sourceKey, targetKey) in mappingPairs {
      if let value = preferences.mapping(forKey: sourceKey),
        preferences.mapping(forKey: targetKey) == nil
      {
        preferences.save(value, forKey: targetKey)
      }
      if deleteLegacy {
        preferences.remove(forKey: sourceKey)
      }
    }

    preferences.save(["1"], forKey: markerKey)
  }

  /// Merge any preferences saved under the pre-handshake `linked-desktop:<id>`
  /// bucket into `gw:<gatewayID>` and clear the temporary bucket. Non-empty
  /// values are merged on top of existing `gw:<gatewayID>` entries so toggles
  /// made offline or before the first handshake persist once identity is bound.
  @MainActor
  public static func migrateLinkedDesktopBucket(
    id: UUID,
    toGatewayID gatewayID: String,
    in preferences: any ChatPreferences
  ) {
    guard !gatewayID.isEmpty else { return }
    let source = GatewayPreferenceScope.linkedDesktop(id)
    let target = GatewayPreferenceScope.gateway(gatewayID)

    let arrayPairs: [(String, String)] = [
      (source.pinKey, target.pinKey),
      (source.pinnedProjectsKey, target.pinnedProjectsKey),
      (source.unreadKey, target.unreadKey),
      (source.mutedKey, target.mutedKey),
    ]
    for (sourceKey, targetKey) in arrayPairs {
      if let pending = preferences.strings(forKey: sourceKey), !pending.isEmpty {
        var merged = preferences.strings(forKey: targetKey) ?? []
        for item in pending where !merged.contains(item) {
          merged.append(item)
        }
        preferences.save(merged, forKey: targetKey)
      }
      preferences.remove(forKey: sourceKey)
    }

    let mappingPairs: [(String, String)] = [
      (source.threadKey, target.threadKey),
      (source.identityKey, target.identityKey),
      (source.reactionKey, target.reactionKey),
      (source.replyKey, target.replyKey),
      (source.draftKey, target.draftKey),
    ]
    for (sourceKey, targetKey) in mappingPairs {
      if let pending = preferences.mapping(forKey: sourceKey), !pending.isEmpty {
        var merged = preferences.mapping(forKey: targetKey) ?? [:]
        for (key, value) in pending {
          merged[key] = value
        }
        preferences.save(merged, forKey: targetKey)
      }
      preferences.remove(forKey: sourceKey)
    }
  }
}
