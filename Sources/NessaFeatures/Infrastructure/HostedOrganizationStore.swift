import Foundation

/// The organization this phone signed in to, kept as one private,
/// atomically replaced file beside the linked desktop's. It holds the
/// origin only: the sign-in's tokens are in the Keychain.
public actor HostedOrganizationFileStore: HostedOrganizationStoring {
  private struct Record: Codable { let organization: HostedOrganization? }
  /// The private-file key: SHA-256 of "hosted-organization".
  private static let key = "aa0229d9491c3406c4d2942a0b4c33a8c9d2f3acf36238b9197bcbc0db2722da"
  private let files: any PrivatePhoneFileAccess
  public init(root: URL) {
    files = PrivatePhoneFiles(
      root: root.appendingPathComponent("HostedOrganization", isDirectory: true),
      maximumBytes: 16 * 1024)
  }
  init(files: any PrivatePhoneFileAccess) { self.files = files }
  public func load() throws -> HostedOrganization? {
    try files.withLock(Self.key) {
      guard let data = try files.read(Self.key) else { return nil }
      return try JSONDecoder().decode(Record.self, from: data).organization
    }
  }
  public func save(_ organization: HostedOrganization) throws {
    try files.withLock(Self.key) {
      try files.write(JSONEncoder().encode(Record(organization: organization)), key: Self.key)
    }
  }
  public func remove() throws {
    try files.withLock(Self.key) {
      try files.write(JSONEncoder().encode(Record(organization: nil)), key: Self.key)
    }
  }
}

/// No organization, for builds that cannot sign in to one.
public actor InMemoryHostedOrganizationStore: HostedOrganizationStoring {
  private var organization: HostedOrganization?
  public init(_ organization: HostedOrganization? = nil) { self.organization = organization }
  public func load() -> HostedOrganization? { organization }
  public func save(_ organization: HostedOrganization) { self.organization = organization }
  public func remove() { organization = nil }
}
