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

@Test func damagedV2IsQuarantinedRecoversV1AndAllowsSubsequentSaves() async throws {
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: root) }
  let directory = root.appendingPathComponent("LinkedDesktop", isDirectory: true)
  let files = PrivatePhoneFiles(root: directory, maximumBytes: 64 * 1024)
  let desktop = sampleDesktop()
  try files.write(
    JSONEncoder().encode(V1Envelope(desktop: desktop)), key: LinkedDesktopsFileStore.v1Key)

  // Corrupt JSON in v2 is quarantined and v1 is recovered into a fresh v2.
  try files.write(Data("{not-valid-json".utf8), key: LinkedDesktopsFileStore.v2Key)
  let store = LinkedDesktopsFileStore(root: root)
  let recovered = try await store.load()
  #expect(recovered == [desktop])

  let quarantinedAfterCorrupt = try FileManager.default.contentsOfDirectory(atPath: directory.path)
    .filter { $0.contains(".corrupt.") }
  #expect(quarantinedAfterCorrupt.count == 1)

  // An older/invalid version (<= currentVersion) is quarantined and allows subsequent saves.
  try files.write(
    JSONEncoder().encode(V2Envelope(version: 1, desktops: [])),
    key: LinkedDesktopsFileStore.v2Key)
  let afterOldVersion = try await store.load()
  #expect(afterOldVersion.isEmpty)

  let replacement = sampleDesktop(name: "MacBook")
  try await store.save(replacement)
  let saved = try await store.load()
  #expect(saved == [replacement])
}

@Test func newerV2VersionIsNotQuarantinedAndThrowsError() async throws {
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: root) }
  let directory = root.appendingPathComponent("LinkedDesktop", isDirectory: true)
  let files = PrivatePhoneFiles(root: directory, maximumBytes: 64 * 1024)
  let futurePayload = Data(#"{"version":99,"desktops":[{"futureField":true}]}"#.utf8)
  try files.write(futurePayload, key: LinkedDesktopsFileStore.v2Key)

  let store = LinkedDesktopsFileStore(root: root)
  await #expect(throws: DesktopLinkFailure.storage) {
    _ = try await store.load()
  }

  // The newer-version file is left untouched and NOT quarantined.
  let remaining = try files.read(LinkedDesktopsFileStore.v2Key)
  #expect(remaining == futurePayload)
  let quarantined = try FileManager.default.contentsOfDirectory(atPath: directory.path)
    .filter { $0.contains(".corrupt.") }
  #expect(quarantined.isEmpty)
}

@Test func damagedV2WithoutV1StartsFreshListAndAllowsSaving() async throws {
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: root) }
  let directory = root.appendingPathComponent("LinkedDesktop", isDirectory: true)
  let files = PrivatePhoneFiles(root: directory, maximumBytes: 64 * 1024)
  try files.write(Data("corrupt".utf8), key: LinkedDesktopsFileStore.v2Key)

  let store = LinkedDesktopsFileStore(root: root)
  let loaded = try await store.load()
  #expect(loaded.isEmpty)

  let added = sampleDesktop(name: "Fresh Mac")
  try await store.save(added)
  #expect(try await store.load() == [added])
}

private actor FailingDesktopStore: LinkedDesktopStoring {
  func load() async throws -> [LinkedDesktop] { throw DesktopLinkFailure.storage }
  func save(_ desktop: LinkedDesktop) async throws { throw DesktopLinkFailure.storage }
  func remember(_ reach: DesktopReach, for id: UUID) async throws {}
  func bind(gatewayID: String, for id: UUID) async throws {}
  func update(address: String?, relay: String?, for id: UUID) async throws {}
  func remove(_ id: UUID) async throws {}
}

private struct UnusedFinder: GatewayFinding {
  func find(within seconds: Double) async -> [FoundGateway] { [] }
}

private struct UnusedLocations: LinkedDesktopLocating {
  func prepare(id: UUID, address: String) async throws -> RetainedSessionLocation {
    throw DesktopLinkFailure.storage
  }
  func discard(id: UUID) async {}
}

private struct UnusedSessions: RetainedSessionFactory {
  func open(_ location: RetainedSessionLocation) async throws -> any RetainedSession {
    throw DesktopLinkFailure.storage
  }
}

@Test @MainActor
func failedLoadInDesktopLinkViewModelPreservesPersistedCurrentPreference() async {
  let preferences = InMemoryChatPreferences()
  let keptID = UUID()
  preferences.save([keptID.uuidString], forKey: DesktopLinkViewModel.currentPreferenceKey)

  let linking = DesktopLinking(
    finder: UnusedFinder(), store: FailingDesktopStore(),
    locations: UnusedLocations(), sessions: UnusedSessions())
  let viewModel = DesktopLinkViewModel(linking: linking, preferences: preferences)
  await viewModel.load()

  #expect(
    preferences.strings(forKey: DesktopLinkViewModel.currentPreferenceKey) == [keptID.uuidString])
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
