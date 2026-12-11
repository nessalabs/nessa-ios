import Foundation

/// A local, stable key for a registered gateway entry (matching its pairing record
/// or native directory UUID), available before any handshake learns `GatewayID`.
public struct GatewayEntryKey: Hashable, Codable, Sendable, RawRepresentable, CustomStringConvertible {
  public let rawValue: UUID

  public init(rawValue: UUID) {
    self.rawValue = rawValue
  }

  public init(_ id: UUID = UUID()) {
    self.rawValue = id
  }

  public var description: String { rawValue.uuidString.lowercased() }
}

/// Where a gateway entry came from.
public enum GatewaySource: Equatable, Codable, Sendable {
  case accountMac(LinkedDesktop)
  case organization(HostedOrganization)
  case address(String)

  public var kind: ComputerKind {
    switch self {
    case .accountMac: return .mac
    case .organization: return .organization
    case .address: return .gateway
    }
  }

  public var defaultLabel: String {
    switch self {
    case .accountMac(let desktop): return desktop.name
    case .organization(let organization): return organization.name
    case .address(let address): return address
    }
  }

  public var linkedAtMs: UInt64 {
    switch self {
    case .accountMac(let desktop): return desktop.linkedAtMs
    case .organization, .address: return 0
    }
  }
}

/// Lifecycle connection state of a single gateway entry.
public enum GatewayConnectionState: String, Hashable, Codable, Sendable, CaseIterable {
  /// The connection policy chose not to connect right now.
  case idle
  /// Establishing the initial connection for this entry.
  case connecting
  /// Connected to the transport and verifying the gateway's identity.
  case identifying
  /// Authenticated and active.
  case connected
  /// Re-establishing a connection that had previously succeeded.
  case reconnecting
  /// The relay reported `.away` or the directory has not heard from the Mac recently.
  case asleep
  /// Could not reach the gateway; eligible to retry.
  case unreachable
  /// Access was revoked or denied. Terminal until re-paired or removed.
  case refused
  /// The pinned endpoint reported a different `GatewayID` than previously bound.
  case identityChanged

  /// Whether this entry holds an active mount or session that must remain
  /// unique per `GatewayID`.
  ///
  /// Both `.connecting` and `.reconnecting` represent an active dial attempt
  /// (differing only in whether this entry has connected before), so both count
  /// as active alongside `.identifying` and `.connected`.
  public var isActiveSession: Bool {
    switch self {
    case .connecting, .identifying, .connected, .reconnecting:
      return true
    case .idle, .asleep, .unreachable, .refused, .identityChanged:
      return false
    }
  }
}

/// Read-only snapshot of a registered gateway entry exposed to higher layers.
public struct GatewaySnapshot: Equatable, Hashable, Codable, Sendable, Identifiable {
  public var id: GatewayEntryKey { key }
  public let key: GatewayEntryKey
  public let gatewayID: GatewayID?
  public let label: String
  public let kind: ComputerKind
  public let status: GatewayConnectionState
  public let detail: String?
  public let lastConnectedAtMs: UInt64?

  public init(
    key: GatewayEntryKey,
    gatewayID: GatewayID? = nil,
    label: String,
    kind: ComputerKind,
    status: GatewayConnectionState,
    detail: String? = nil,
    lastConnectedAtMs: UInt64? = nil
  ) {
    self.key = key
    self.gatewayID = gatewayID
    self.label = label
    self.kind = kind
    self.status = status
    self.detail = detail
    self.lastConnectedAtMs = lastConnectedAtMs
  }
}
