import Foundation

/// A project's file read whole through a port that gives it in parts.
struct ProjectFileReader: Sendable {
  enum Outcome: Equatable, Sendable {
    /// The file's text; `cut` when it goes on after `maximumBytes`.
    case text(String, cut: Bool)
    case binary(size: Int)
    case missing
  }

  /// The most of a file the phone reads.
  static let maximumBytes = 1024 * 1024
  /// Parts asked for at once after the first.
  static let width = 4
  /// How often a file that changes while it is read is started over.
  static let attempts = 3

  let port: any ProjectFilesGateway
  let project: String

  func read(_ path: String) async throws -> Outcome {
    for _ in 0..<Self.attempts {
      if let outcome = try await readOnce(path) { return outcome }
    }
    throw WorkRefusal(code: "file_keeps_changing")
  }

  /// Nil when the file changed between two parts.
  private func readOnce(_ path: String) async throws -> Outcome? {
    let first: Data
    let size: Int
    let version: String
    switch try await port.read(path, in: project, from: 0) {
    case .missing: return .missing
    case .binary(let size): return .binary(size: size)
    case .bytes(let data, let whole, let named): (first, size, version) = (data, whole, named)
    }
    let wanted = min(size, Self.maximumBytes)
    guard first.count < wanted else {
      return Self.text(first.prefix(wanted), of: size)
    }
    guard !first.isEmpty else { throw NessaGatewayError.invalidFrame }
    let offsets = Array(stride(from: first.count, to: wanted, by: first.count))
    var parts: [Int: Data] = [0: first]
    let whole = try await withThrowingTaskGroup(of: (Int, Data)?.self) { group in
      func ask(_ offset: Int) {
        let end = min(offset + first.count, wanted)
        group.addTask { try await self.range(offset..<end, of: path, version: version) }
      }
      offsets.prefix(Self.width).forEach(ask)
      var next = Self.width
      while let part = try await group.next() {
        guard let part else {
          group.cancelAll()
          return false
        }
        parts[part.0] = part.1
        if next < offsets.count { ask(offsets[next]) }
        next += 1
      }
      return true
    }
    guard whole else { return nil }
    var data = Data(capacity: wanted)
    for offset in [0] + offsets { data += parts[offset] ?? Data() }
    return Self.text(data.prefix(wanted), of: size)
  }

  /// All bytes of `range`, however few each answer carries; nil once the file changed.
  private func range(_ range: Range<Int>, of path: String, version: String) async throws
    -> (Int, Data)?
  {
    var data = Data()
    while data.count < range.count {
      try Task.checkCancellation()
      guard
        case .bytes(let more, _, let named) = try await port.read(
          path, in: project, from: range.lowerBound + data.count),
        named == version, !more.isEmpty
      else { return nil }
      data += more.prefix(range.count - data.count)
    }
    return (range.lowerBound, data)
  }

  private static func text(_ data: Data, of size: Int) -> Outcome {
    let cut = data.count < size
    guard !TextFileContent.looksBinary(data), let text = TextFileContent.decode(data, cut: cut)
    else { return .binary(size: size) }
    guard cut, let end = text.lastIndex(where: \.isNewline) else { return .text(text, cut: cut) }
    return .text(String(text[..<end]), cut: true)
  }
}
