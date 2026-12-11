import Foundation
import Testing

@testable import NessaFeatures

private func sampleDesktop(id: UUID = UUID(), name: String = "Studio") -> LinkedDesktop {
  LinkedDesktop(
    id: id, name: name, gateway: "nk-studio", address: "", receiver: "r1",
    linkedAtMs: 1_234, relay: "relay.nessa.dev:443", fingerprint: "F98D 04C0 7851 5FD8",
    gatewayID: "gw-studio-1", nativeKey: "nk-studio")
}

private struct V1Envelope: Codable { let desktop: LinkedDesktop? }
private struct V2Envelope: Codable {
  let version: Int
  let desktops: [LinkedDesktop]
}

@Test func v1RecordMigratesToV2KeepingUUIDAndClearingV1() async throws {
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: root) }
  let files = PrivatePhoneFiles(
    root: root.appendingPathComponent("LinkedDesktop", isDirectory: true),
    maximumBytes: 64 * 1024)
  let originalID = UUID()
  let desktop = sampleDesktop(id: originalID)
  try files.write(
    JSONEncoder().encode(V1Envelope(desktop: desktop)), key: LinkedDesktopsFileStore.v1Key)

  let store = LinkedDesktopsFileStore(root: root)
  let loaded = try await store.load()
  #expect(loaded == [desktop])
  #expect(loaded.first?.id == originalID)

  // v2 file exists with version 2 and the exact migrated record.
  let v2Data = try #require(try files.read(LinkedDesktopsFileStore.v2Key))
  let v2 = try JSONDecoder().decode(V2Envelope.self, from: v2Data)
  #expect(v2.version == 2)
  #expect(v2.desktops == [desktop])

  // v1 file was cleared to {desktop: nil}.
  let v1Data = try #require(try files.read(LinkedDesktopsFileStore.v1Key))
  let v1 = try JSONDecoder().decode(V1Envelope.self, from: v1Data)
  #expect(v1.desktop == nil)
}

@Test func v1NilRecordMigratesToEmptyV2() async throws {
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: root) }
  let files = PrivatePhoneFiles(
    root: root.appendingPathComponent("LinkedDesktop", isDirectory: true),
    maximumBytes: 64 * 1024)
  try files.write(
    JSONEncoder().encode(V1Envelope(desktop: nil)), key: LinkedDesktopsFileStore.v1Key)

  let store = LinkedDesktopsFileStore(root: root)
  let loaded = try await store.load()
  #expect(loaded.isEmpty)

  let v2Data = try #require(try files.read(LinkedDesktopsFileStore.v2Key))
  let v2 = try JSONDecoder().decode(V2Envelope.self, from: v2Data)
  #expect(v2.version == 2)
  #expect(v2.desktops.isEmpty)
}

@Test func damagedV2ThrowsWithoutLosingV1() async throws {
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: root) }
  let files = PrivatePhoneFiles(
    root: root.appendingPathComponent("LinkedDesktop", isDirectory: true),
    maximumBytes: 64 * 1024)
  let desktop = sampleDesktop()
  try files.write(
    JSONEncoder().encode(V1Envelope(desktop: desktop)), key: LinkedDesktopsFileStore.v1Key)

  // Corrupt JSON in v2.
  try files.write(Data("{not-valid-json".utf8), key: LinkedDesktopsFileStore.v2Key)
  let store = LinkedDesktopsFileStore(root: root)
  await #expect(throws: Error.self) {
    _ = try await store.load()
  }
  // v1 must still be intact.
  let v1AfterCorrupt = try JSONDecoder().decode(
    V1Envelope.self, from: try #require(try files.read(LinkedDesktopsFileStore.v1Key)))
  #expect(v1AfterCorrupt.desktop == desktop)

  // Wrong version in v2 must also throw without touching v1.
  try files.write(
    JSONEncoder().encode(V2Envelope(version: 99, desktops: [])),
    key: LinkedDesktopsFileStore.v2Key)
  await #expect(throws: Error.self) {
    _ = try await store.load()
  }
  let v1AfterBadVersion = try JSONDecoder().decode(
    V1Envelope.self, from: try #require(try files.read(LinkedDesktopsFileStore.v1Key)))
  #expect(v1AfterBadVersion.desktop == desktop)
}

@Test func migrationIsIdempotent() async throws {
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: root) }
  let files = PrivatePhoneFiles(
    root: root.appendingPathComponent("LinkedDesktop", isDirectory: true),
    maximumBytes: 64 * 1024)
  let desktop = sampleDesktop()
  try files.write(
    JSONEncoder().encode(V1Envelope(desktop: desktop)), key: LinkedDesktopsFileStore.v1Key)

  let store = LinkedDesktopsFileStore(root: root)
  let first = try await store.load()
  let second = try await store.load()
  #expect(first == [desktop])
  #expect(second == [desktop])

  // Even if v1 were still populated alongside an already-written v2 (crash before clearing v1),
  // loading reads v2 without duplicating the entry.
  try files.write(
    JSONEncoder().encode(V1Envelope(desktop: desktop)), key: LinkedDesktopsFileStore.v1Key)
  let third = try await store.load()
  #expect(third == [desktop])
}
