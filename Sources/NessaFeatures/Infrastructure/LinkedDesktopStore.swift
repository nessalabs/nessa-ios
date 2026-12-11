import Darwin
import Foundation

/// The linked desktops, kept as one private, atomically replaced v2 file.
/// On first load when v2 is absent, any single v1 record is migrated in place
/// (keeping its UUID) before clearing v1. A damaged v2 file is quarantined so
/// pairing is never blocked forever, falling back to v1 if present or a fresh list.
/// A v2 file whose version is newer than supported is left untouched and throws.
public actor LinkedDesktopsFileStore: LinkedDesktopStoring {
  private struct V1Record: Codable { let desktop: LinkedDesktop? }
  private struct VersionHeader: Decodable { let version: Int }
  private struct V2Record: Codable {
    let version: Int
    let desktops: [LinkedDesktop]
  }
  private static let currentVersion = 2
  /// Legacy v1 private-file key: SHA-256 of "linked-desktop".
  static let v1Key = "dee4fb305789412a729af34141963fbec8b29e3c1b0b46feeda8899475519933"
  /// Current v2 private-file key: SHA-256 of "linked-desktops".
  static let v2Key = "a860e2f4927d1962b0fa11b7ff61cdcd0483e79c83b57ec66b5b9d7293f0ba2c"
  private let files: any PrivatePhoneFileAccess
  public init(root: URL) {
    files = PrivatePhoneFiles(
      root: root.appendingPathComponent("LinkedDesktop", isDirectory: true),
      maximumBytes: 64 * 1024)
  }
  init(files: any PrivatePhoneFileAccess) { self.files = files }

  public func load() throws -> [LinkedDesktop] {
    try files.withLock(Self.v2Key) {
      try loadLocked()
    }
  }

  public func save(_ desktop: LinkedDesktop) throws {
    try files.withLock(Self.v2Key) {
      var desktops = try loadLocked()
      if let index = desktops.firstIndex(where: { $0.id == desktop.id }) {
        desktops[index] = desktop
      } else {
        desktops.append(desktop)
      }
      try writeV2(desktops)
    }
  }

  public func remember(_ reach: DesktopReach, for id: UUID) throws {
    try files.withLock(Self.v2Key) {
      var desktops = try loadLocked()
      guard let index = desktops.firstIndex(where: { $0.id == id }) else { return }
      let updated = desktops[index].learning(reach)
      guard updated != desktops[index] else { return }
      desktops[index] = updated
      try writeV2(desktops)
    }
  }

  public func bind(gatewayID: String, for id: UUID) throws {
    guard !gatewayID.isEmpty else { return }
    try files.withLock(Self.v2Key) {
      var desktops = try loadLocked()
      guard let index = desktops.firstIndex(where: { $0.id == id }),
        desktops[index].gatewayID != gatewayID
      else { return }
      desktops[index] = desktops[index].binding(gatewayID: gatewayID)
      try writeV2(desktops)
    }
  }

  public func update(address: String?, relay: String?, for id: UUID) throws {
    try files.withLock(Self.v2Key) {
      var desktops = try loadLocked()
      guard let index = desktops.firstIndex(where: { $0.id == id }) else { return }
      let updated = desktops[index].updating(address: address, relay: relay)
      guard updated != desktops[index] else { return }
      desktops[index] = updated
      try writeV2(desktops)
    }
  }

  public func remove(_ id: UUID) throws {
    try files.withLock(Self.v2Key) {
      var desktops = try loadLocked()
      let before = desktops.count
      desktops.removeAll { $0.id == id }
      guard desktops.count != before else { return }
      try writeV2(desktops)
    }
  }

  /// Reads v2 while holding the v2 lock. When v2 is absent, migrates any v1
  /// record into v2 and clears v1; when v2 has a version newer than supported,
  /// leaves it untouched and throws; when v2 is otherwise damaged, quarantines
  /// it and falls back to migrating v1 (if present) or starting a fresh list.
  private func loadLocked() throws -> [LinkedDesktop] {
    if let data = try files.read(Self.v2Key) {
      if let header = try? JSONDecoder().decode(VersionHeader.self, from: data),
        header.version > Self.currentVersion
      {
        throw DesktopLinkFailure.storage
      }
      if let record = try? JSONDecoder().decode(V2Record.self, from: data),
        record.version == Self.currentVersion
      {
        return record.desktops
      }
      try files.quarantine(Self.v2Key)
    }
    return try files.withLock(Self.v1Key) {
      guard let v1Data = try files.read(Self.v1Key) else { return [] }
      let v1 = try JSONDecoder().decode(V1Record.self, from: v1Data)
      let migrated = v1.desktop.map { [$0] } ?? []
      try writeV2(migrated)
      try files.write(JSONEncoder().encode(V1Record(desktop: nil)), key: Self.v1Key)
      return migrated
    }
  }

  private func writeV2(_ desktops: [LinkedDesktop]) throws {
    try files.write(
      JSONEncoder().encode(V2Record(version: Self.currentVersion, desktops: desktops)),
      key: Self.v2Key)
  }
}

/// A linked desktop's native state, in its own directory under the trusted
/// root (`LinkedDesktops/<id>`), created owner-only without following links
/// as `PhoneNativeLocations` creates a profile's.
public actor LinkedDesktopLocations: LinkedDesktopLocating {
  private let root: URL
  public init(root: URL) { self.root = root }
  public func prepare(id: UUID, address: String) throws -> RetainedSessionLocation {
    try FileManager.default.createDirectory(
      at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let anchor = open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
    guard anchor >= 0 else { throw DesktopLinkFailure.storage }
    var descriptors = [anchor]
    defer { for descriptor in descriptors.reversed() { close(descriptor) } }
    let components = LinkedDesktop.directoryComponents(for: id)
    for component in components {
      descriptors.append(try child(component, parent: descriptors.last!))
    }
    return RetainedSessionLocation(
      root: root.path, directory: components.joined(separator: "/"), address: address)
  }
  public func discard(id: UUID) {
    let directory = LinkedDesktop.directoryComponents(for: id).reduce(root) {
      $0.appendingPathComponent($1, isDirectory: true)
    }
    try? FileManager.default.removeItem(at: directory)
  }
  private func child(_ name: String, parent: Int32) throws -> Int32 {
    guard mkdirat(parent, name, 0o700) == 0 || errno == EEXIST else {
      throw DesktopLinkFailure.storage
    }
    let descriptor = openat(parent, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
    guard descriptor >= 0 else { throw DesktopLinkFailure.storage }
    return descriptor
  }
}
