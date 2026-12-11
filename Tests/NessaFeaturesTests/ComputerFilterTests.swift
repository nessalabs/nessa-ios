import Foundation
import Testing

@testable import NessaFeatures

@Suite struct ComputerFilterTests {
  private static let studioID = GatewayID(rawValue: "gw-studio")!
  private static let miniID = GatewayID(rawValue: "gw-mini")!
  private static let orgID = GatewayID(rawValue: "gw-org")!

  private static let studio = Computer(
    gatewayID: studioID, label: "Studio", kind: .mac, status: .connected)
  private static let mini = Computer(
    gatewayID: miniID, label: "Mini", kind: .mac, status: .connected)
  private static let asleepMini = Computer(
    gatewayID: miniID, label: "Mini", kind: .mac, status: .asleep)

  @Test func computersOfFiltersUnknownGatewayIDAndSortsByLabel() {
    let snapshots = [
      GatewaySnapshot(
        key: GatewayEntryKey(), gatewayID: Self.studioID, label: "Studio", kind: .mac,
        status: .connected),
      GatewaySnapshot(
        key: GatewayEntryKey(), gatewayID: nil, label: "Unidentified", kind: .mac,
        status: .connecting),
      GatewaySnapshot(
        key: GatewayEntryKey(), gatewayID: Self.miniID, label: "Mini", kind: .mac,
        status: .asleep),
    ]

    let computers = Computers.computers(of: snapshots)
    #expect(computers.map(\.gatewayID) == [Self.miniID, Self.studioID])
    #expect(computers.map(\.label) == ["Mini", "Studio"])
  }

  @Test func computersOfBreaksEqualLabelTiesByteWiseOnGatewayID() {
    let composed = GatewayID(rawValue: "\u{00E9}")! // UTF-8: 0xC3 0xA9
    let decomposed = GatewayID(rawValue: "e\u{0301}")! // UTF-8: 0x65 0xCC 0x81
    let snapComposed = GatewaySnapshot(
      key: GatewayEntryKey(), gatewayID: composed, label: "Studio", kind: .mac, status: .connected)
    let snapDecomposed = GatewaySnapshot(
      key: GatewayEntryKey(), gatewayID: decomposed, label: "Studio", kind: .mac, status: .connected
    )

    let forward = Computers.computers(of: [snapComposed, snapDecomposed])
    let reverse = Computers.computers(of: [snapDecomposed, snapComposed])
    #expect(forward.map(\.gatewayID) == [decomposed, composed])
    #expect(reverse.map(\.gatewayID) == [decomposed, composed])
  }

  @Test func parseAndSerializeRoundTrip() {
    #expect(Computers.parse(nil) == .all)
    #expect(Computers.parse("") == .all)
    #expect(Computers.parse("all") == .all)
    #expect(Computers.serialize(.all) == "all")

    let filter = ComputerFilter.one(Self.studioID)
    let serialized = Computers.serialize(filter)
    #expect(serialized == "gw-studio")
    #expect(Computers.parse(serialized) == filter)
  }

  @Test func serializeAndShownFilterRejectStandInGatewayIDs() {
    let standIn = GatewayID.standIn("entry:1234")
    let filter = ComputerFilter.one(standIn)

    #expect(filter.serialized == ComputerFilter.allToken)
    #expect(Computers.serialize(filter) == ComputerFilter.allToken)
    #expect(Computers.parse(filter.serialized) == .all)
    #expect(Computers.shownFilter(filter, computers: [Self.studio, Self.mini]) == .all)
  }

  @Test func shownFilterFallsBackWhenFewerThanTwoOrTargetGone() {
    let chosen = ComputerFilter.one(Self.studioID)

    #expect(Computers.shownFilter(chosen, computers: []) == .all)
    #expect(Computers.shownFilter(chosen, computers: [Self.studio]) == .all)
    #expect(Computers.shownFilter(chosen, computers: [Self.studio, Self.mini]) == chosen)
    #expect(Computers.shownFilter(.one(Self.orgID), computers: [Self.studio, Self.mini]) == .all)
    #expect(Computers.shownFilter(.all, computers: [Self.studio, Self.mini]) == .all)
  }

  @Test func showsMatchesAllOrSingleGateway() {
    #expect(Computers.shows(.all, gatewayID: Self.studioID))
    #expect(Computers.shows(.all, gatewayID: Self.miniID))
    #expect(Computers.shows(.one(Self.studioID), gatewayID: Self.studioID))
    #expect(!Computers.shows(.one(Self.studioID), gatewayID: Self.miniID))
  }

  @Test func projectGroupsUnheadedForSingleComputerOrSingleFilter() {
    let ch1 = GatewayItem(gateway: Self.studioID, rawID: "c1", value: "App")
    let ch2 = GatewayItem(gateway: Self.miniID, rawID: "c2", value: "Server")

    let singleComputer = Computers.projectGroups([ch1], computers: [Self.studio], filter: .all)
    #expect(singleComputer.count == 1)
    #expect(singleComputer[0].headed == false)
    #expect(singleComputer[0].computer == nil)
    #expect(singleComputer[0].channels == [ch1])

    let filtered = Computers.projectGroups(
      [ch1, ch2], computers: [Self.mini, Self.studio], filter: .one(Self.studioID))
    #expect(filtered.count == 1)
    #expect(filtered[0].headed == false)
    #expect(filtered[0].computer == Self.studio)
    #expect(filtered[0].channels == [ch1])
  }

  @Test func projectGroupsHeadedPerComputerWhenAllWithMultipleComputers() {
    let ch1 = GatewayItem(gateway: Self.studioID, rawID: "c1", value: "App")
    let ch2 = GatewayItem(gateway: Self.miniID, rawID: "c2", value: "Server")
    let orphan = GatewayItem(gateway: Self.orgID, rawID: "c3", value: "Orphan")

    let groups = Computers.projectGroups(
      [ch1, ch2, orphan], computers: [Self.mini, Self.studio], filter: .all)

    #expect(groups.count == 3)
    #expect(groups[0].computer == Self.mini)
    #expect(groups[0].headed == true)
    #expect(groups[0].channels == [ch2])

    #expect(groups[1].computer == Self.studio)
    #expect(groups[1].headed == true)
    #expect(groups[1].channels == [ch1])

    #expect(groups[2].computer == nil)
    #expect(groups[2].headed == false)
    #expect(groups[2].channels == [orphan])
  }

  @Test func newChatTargetChoosesInPriorityOrder() {
    // 1. Filter's Mac wins over lastUsed and connected computers.
    #expect(
      NewChatTarget.choose(
        filter: .one(Self.miniID),
        lastUsed: Self.studioID,
        computers: [Self.studio, Self.asleepMini]
      ) == Self.miniID
    )

    // 2. Last-used Mac if connected when filter is .all.
    #expect(
      NewChatTarget.choose(
        filter: .all,
        lastUsed: Self.miniID,
        computers: [Self.studio, Self.mini]
      ) == Self.miniID
    )

    // 3. If last-used is not connected, fall back to the only connected computer.
    #expect(
      NewChatTarget.choose(
        filter: .all,
        lastUsed: Self.miniID,
        computers: [Self.studio, Self.asleepMini]
      ) == Self.studioID
    )

    // 4. Multiple connected and no lastUsed -> nil (ask).
    #expect(
      NewChatTarget.choose(
        filter: .all,
        lastUsed: nil,
        computers: [Self.studio, Self.mini]
      ) == nil
    )

    // 4b. None connected -> nil (ask).
    #expect(
      NewChatTarget.choose(
        filter: .all,
        lastUsed: Self.miniID,
        computers: [Self.asleepMini]
      ) == nil
    )

    // Filter pointing to a gone computer falls through to lastUsed / only connected.
    #expect(
      NewChatTarget.choose(
        filter: .one(Self.orgID),
        lastUsed: nil,
        computers: [Self.studio, Self.asleepMini]
      ) == Self.studioID
    )
  }
}
