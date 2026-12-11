import Foundation
import Testing

@testable import NessaFeatures

@Suite struct GatewayRegistryStateTests {
  private static let studioID = GatewayID(rawValue: "gw-studio")!
  private static let rotatedID = GatewayID(rawValue: "gw-studio-reset")!

  private static func macEntry(
    key: GatewayEntryKey = GatewayEntryKey(),
    name: String = "Studio",
    linkedAtMs: UInt64,
    gatewayID: GatewayID? = nil,
    status: GatewayConnectionState = .identifying
  ) -> GatewayRegistryEntry {
    let desktop = LinkedDesktop(
      id: key.rawValue,
      name: name,
      gateway: "pub-\(key.rawValue.uuidString.prefix(6))",
      address: "",
      receiver: "recv",
      linkedAtMs: linkedAtMs
    )
    return GatewayRegistryEntry(
      key: key,
      source: .accountMac(desktop),
      gatewayID: gatewayID,
      status: status,
      linkedAtMs: linkedAtMs
    )
  }

  @Test func twoPairingsReportingSameIDKeepNewestWhenNeitherConnected() {
    let olderKey = GatewayEntryKey()
    let newerKey = GatewayEntryKey()
    var registry = GatewayRegistryState(entries: [
      Self.macEntry(key: olderKey, linkedAtMs: 1_000, status: .identifying),
      Self.macEntry(key: newerKey, linkedAtMs: 2_000, status: .identifying),
    ])

    let first = registry.admit(olderKey, reported: Self.studioID)
    #expect(first == .admitted)
    #expect(registry.satisfiesUniqueActiveGatewayInvariant)

    let second = registry.admit(newerKey, reported: Self.studioID)
    #expect(second == .duplicate(keep: newerKey, retire: [olderKey]))
    #expect(registry.entries[newerKey]?.gatewayID == Self.studioID)
    #expect(registry.entries[olderKey] == nil)
    #expect(registry.activeEntries(for: Self.studioID).count == 1)
    #expect(registry.satisfiesUniqueActiveGatewayInvariant)
  }

  @Test func liveConnectedEntryIsNeverDroppedForNewerPairing() {
    let connectedKey = GatewayEntryKey()
    let newerPairingKey = GatewayEntryKey()
    var registry = GatewayRegistryState(entries: [
      Self.macEntry(
        key: connectedKey, linkedAtMs: 1_000, gatewayID: Self.studioID, status: .connected),
      Self.macEntry(key: newerPairingKey, linkedAtMs: 9_000, status: .identifying),
    ])

    let admission = registry.admit(newerPairingKey, reported: Self.studioID)
    #expect(admission == .duplicate(keep: connectedKey, retire: [newerPairingKey]))
    #expect(registry.entries[connectedKey]?.status == .connected)
    #expect(registry.entries[newerPairingKey] == nil)
    #expect(registry.satisfiesUniqueActiveGatewayInvariant)
  }

  @Test func rekeysOnGatewayIDChangeAndMergesIfNewIDAlreadyOwned() {
    let keyA = GatewayEntryKey()
    let keyB = GatewayEntryKey()
    var registry = GatewayRegistryState(entries: [
      Self.macEntry(key: keyA, linkedAtMs: 1_000, gatewayID: Self.studioID, status: .identifying),
      Self.macEntry(key: keyB, linkedAtMs: 2_000, gatewayID: nil, status: .idle),
    ])

    // Same pinned record reports a new GatewayID -> .rekeyed(from:).
    let rekeyed = registry.admit(keyA, reported: Self.rotatedID)
    #expect(rekeyed == .rekeyed(from: Self.studioID))
    #expect(registry.entries[keyA]?.gatewayID == Self.rotatedID)

    // If another entry already owns the new ID, they merge instead.
    registry.updateStatus(.connected, for: keyA)
    let collision = registry.admit(keyB, reported: Self.rotatedID)
    #expect(collision == .duplicate(keep: keyA, retire: [keyB]))
    #expect(registry.entries.count == 1)
  }

  @Test func addressUpsertLeavesNoDuplicate() {
    var registry = GatewayRegistryState()
    let firstKey = registry.upsertAddress("127.0.0.1:47650")
    let secondKey = registry.upsertAddress("127.0.0.1:47650")
    let thirdKey = registry.upsertAddress("127.0.0.1:47651")

    #expect(firstKey == secondKey)
    #expect(firstKey != thirdKey)
    #expect(registry.entries.count == 2)
  }

  @Test func admitRefusesUnknownOrRetiredKey() {
    let activeKey = GatewayEntryKey()
    let retiredKey = GatewayEntryKey()
    var registry = GatewayRegistryState(entries: [
      Self.macEntry(key: activeKey, linkedAtMs: 1_000, gatewayID: Self.studioID, status: .connected),
      Self.macEntry(key: retiredKey, linkedAtMs: 2_000, status: .identifying),
    ])

    // Unknown key never registered -> refused.
    let unknownKey = GatewayEntryKey()
    #expect(registry.admit(unknownKey, reported: Self.studioID) == .refused)
    #expect(registry.entries.count == 2)

    // Retired/removed key finishing a late handshake -> refused.
    _ = registry.remove(retiredKey)
    #expect(registry.admit(retiredKey, reported: Self.studioID) == .refused)
    #expect(registry.entries[retiredKey] == nil)
    #expect(registry.entries[activeKey]?.gatewayID == Self.studioID)
  }

  @Test func tieBreakProtectsReconnectingAndResolvesMultipleClaimantsDeterministically() {
    // 1. Reconnecting entry is protected over a newer identifying pairing.
    let reconnectingKey = GatewayEntryKey()
    let newerIdentifyingKey = GatewayEntryKey()
    var registry = GatewayRegistryState(entries: [
      Self.macEntry(
        key: reconnectingKey, linkedAtMs: 1_000, gatewayID: Self.studioID, status: .reconnecting),
      Self.macEntry(key: newerIdentifyingKey, linkedAtMs: 9_000, status: .identifying),
    ])

    let admission = registry.admit(newerIdentifyingKey, reported: Self.studioID)
    #expect(admission == .duplicate(keep: reconnectingKey, retire: [newerIdentifyingKey]))
    #expect(registry.entries[reconnectingKey]?.status == .reconnecting)
    #expect(registry.entries[newerIdentifyingKey] == nil)

    // 2. Connected beats reconnecting even when reconnecting is newer.
    let connectedKey = GatewayEntryKey()
    let newerReconnectingKey = GatewayEntryKey()
    var registry2 = GatewayRegistryState(entries: [
      Self.macEntry(
        key: connectedKey, linkedAtMs: 1_000, gatewayID: Self.studioID, status: .connected),
      Self.macEntry(key: newerReconnectingKey, linkedAtMs: 9_000, status: .reconnecting),
    ])
    let admission2 = registry2.admit(newerReconnectingKey, reported: Self.studioID)
    #expect(admission2 == .duplicate(keep: connectedKey, retire: [newerReconnectingKey]))

    // 3. When >2 entries claim the same ID, winner selection is deterministic regardless of order
    //    and ALL losers are retired in one call so Computers never shows duplicates.
    let kLow = GatewayEntryKey(UUID(uuidString: "00000000-0000-0000-0000-000000000001")!)
    let kMid = GatewayEntryKey(UUID(uuidString: "00000000-0000-0000-0000-000000000002")!)
    let kHigh = GatewayEntryKey(UUID(uuidString: "00000000-0000-0000-0000-000000000003")!)
    let eLow = Self.macEntry(key: kLow, linkedAtMs: 5_000, gatewayID: Self.studioID, status: .idle)
    let eMid = Self.macEntry(key: kMid, linkedAtMs: 5_000, gatewayID: Self.studioID, status: .idle)
    let eHigh = Self.macEntry(key: kHigh, linkedAtMs: 5_000, status: .identifying)

    var regA = GatewayRegistryState(entries: [eLow, eMid, eHigh])
    var regB = GatewayRegistryState(entries: [eMid, eLow, eHigh])
    #expect(regA.admit(kHigh, reported: Self.studioID) == .duplicate(keep: kLow, retire: [kMid, kHigh]))
    #expect(regB.admit(kHigh, reported: Self.studioID) == .duplicate(keep: kLow, retire: [kMid, kHigh]))
    #expect(Array(regA.entries.keys) == [kLow])
    #expect(Array(regB.entries.keys) == [kLow])

    let snapshots = regA.entries.values.map {
      GatewaySnapshot(
        key: $0.key,
        gatewayID: $0.gatewayID,
        label: $0.source.defaultLabel,
        kind: $0.source.kind,
        status: $0.status
      )
    }
    #expect(Computers.computers(of: snapshots).count == 1)

    // 4. When the incoming entry wins over >1 existing claimants, all existing losers are retired.
    let eIncomingNewer = Self.macEntry(key: kHigh, linkedAtMs: 9_000, status: .identifying)
    var regC = GatewayRegistryState(entries: [eLow, eMid, eIncomingNewer])
    #expect(regC.admit(kHigh, reported: Self.studioID) == .duplicate(keep: kHigh, retire: [kLow, kMid]))
    #expect(Array(regC.entries.keys) == [kHigh])
    #expect(regC.entries[kHigh]?.gatewayID == Self.studioID)
  }

  @Test func canMountAndInvariantTreatConnectingAndReconnectingConsistently() {
    #expect(GatewayConnectionState.connecting.isActiveSession == true)
    #expect(GatewayConnectionState.identifying.isActiveSession == true)
    #expect(GatewayConnectionState.connected.isActiveSession == true)
    #expect(GatewayConnectionState.reconnecting.isActiveSession == true)
    #expect(GatewayRegistryState.activeStates.contains(.connecting))
    #expect(GatewayRegistryState.activeStates.contains(.reconnecting))

    let keyA = GatewayEntryKey()
    let keyB = GatewayEntryKey()

    for activeStatus in [
      GatewayConnectionState.connecting, .identifying, .connected, .reconnecting,
    ] {
      let registry = GatewayRegistryState(entries: [
        Self.macEntry(key: keyA, linkedAtMs: 1_000, gatewayID: Self.studioID, status: activeStatus),
        Self.macEntry(key: keyB, linkedAtMs: 2_000, gatewayID: Self.studioID, status: .idle),
      ])
      #expect(registry.canMount(keyA) == true)
      #expect(registry.canMount(keyB) == false)
      #expect(registry.satisfiesUniqueActiveGatewayInvariant == true)
    }

    let violated = GatewayRegistryState(entries: [
      Self.macEntry(key: keyA, linkedAtMs: 1_000, gatewayID: Self.studioID, status: .connecting),
      Self.macEntry(key: keyB, linkedAtMs: 2_000, gatewayID: Self.studioID, status: .connecting),
    ])
    #expect(violated.satisfiesUniqueActiveGatewayInvariant == false)
  }
}
