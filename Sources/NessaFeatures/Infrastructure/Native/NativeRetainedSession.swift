import Foundation
import NessaNative

public struct NativeRetainedSessionFactory: RetainedSessionFactory {
  private let opening: @Sendable (RetainedSessionLocation) async throws -> NativeSessionWorker
  public init() {
    opening = { location in
      try await NativeSessionWorker.open(
        root: location.root, directory: location.directory,
        address: NativeRetainedSessionFactory.dialed(location.address), relay: location.relay)
    }
  }
  // Infrastructure-only seam for proving ownership after actual native construction.
  init(opening: @escaping @Sendable (RetainedSessionLocation) async throws -> NativeSessionWorker) {
    self.opening = opening
  }
  /// The address the native opener dials: none for a desktop known only
  /// through its relay, as one the Nessa account introduced.
  static func dialed(_ address: String) -> String? { address.isEmpty ? nil : address }
  public func open(_ location: RetainedSessionLocation) async throws -> any RetainedSession {
    let opening = opening
    return try await NativeRetainedExecutor.run {
      let worker = try await opening(location)
      // Queued native construction cannot be abandoned. A cancelled opener drains it.
      if Task.isCancelled {
        try await worker.close()
        throw RetainedSessionError.cancelled
      }
      return NativeRetainedSession(worker: worker)
    }
  }
}

/// A retained session the Nessa account can introduce this phone on. Only
/// sessions this factory opened are; the account adapter checks for it.
protocol NativeIntroducing: Sendable {
  func introduce(cloud: NativeNessaCloud, computer: NativeCloudComputer, deviceName: String)
    async throws -> CloudIntroduction
}

private final class NativeRetainedSession: RetainedSession, NativeIntroducing {
  private let worker: NativeSessionWorker
  init(worker: NativeSessionWorker) { self.worker = worker }

  func introduce(cloud: NativeNessaCloud, computer: NativeCloudComputer, deviceName: String)
    async throws -> CloudIntroduction
  {
    try await NativeRetainedExecutor.run { [worker] in
      let receipt = try await worker.introduce(
        cloud: cloud, computer: computer, deviceName: deviceName,
        capture: { NativeRetainedCapture.capture($0) })
      // Only for the person to compare; a failed read leaves it out.
      let fingerprint = try? await worker.enrollmentShortFingerprint()
      return CloudIntroduction(receipt: receipt, fingerprint: fingerprint ?? nil)
    }
  }

  func localEnrollment() async throws -> RetainedLocalEnrollment? {
    try await NativeRetainedExecutor.run { [worker] in
      try await worker.localEnrollment(capture: { $0.map { NativeRetainedCapture.capture($0) } })
    }
  }
  func enroll(code: String) async throws -> RetainedEnrollmentReceipt {
    try await NativeRetainedExecutor.run { [worker] in
      try await worker.enroll(code: code, capture: { NativeRetainedCapture.capture($0) })
    }
  }
  func retry(code: String) async throws -> RetainedRetry {
    try await NativeRetainedExecutor.run { [worker] in
      try await worker.retry(code: code, capture: { NativeRetainedCapture.capture($0) })
    }
  }
  func status() async throws -> RetainedStatus {
    try await NativeRetainedExecutor.run { [worker] in
      try await worker.status(capture: { NativeRetainedCapture.capture($0) })
    }
  }
  func refresh() async throws -> RetainedRefresh {
    try await NativeRetainedExecutor.run { [worker] in
      try await worker.refresh(capture: { NativeRetainedCapture.capture($0) })
    }
  }
  func cataloguePage(after: RetainedEntryKey?, maximum: UInt32) async throws
    -> RetainedCataloguePage?
  {
    try await NativeRetainedExecutor.run { [worker] in
      let key = try after.map { try NativeEntryKey(creation: $0.creation, id: $0.id) }
      // Saved reads answer for the receiver bound now; a replaced or purged one reads nothing.
      let stamp = try await worker.bindSavedReceiver()
      return try await worker.publishedCataloguePage(
        stamp: stamp, after: key, maximum: maximum,
        capture: { $0.map { NativeRetainedCapture.capture($0) } })
    }
  }
  func transcript(conversation: String, revision: UUID) async throws -> RetainedTranscript {
    try await NativeRetainedExecutor.run { [worker] in
      let stamp = try await worker.bindSavedReceiver()
      return try await worker.publishedTranscript(
        stamp: stamp, conversation: conversation, revision: revision.uuidString.lowercased(),
        capture: {
          NativeRetainedCapture.transcript($0, conversation: conversation, revision: revision)
        })
    }
  }
  func purgeReceipt(receiver: String) async throws -> RetainedPurge? {
    try await NativeRetainedExecutor.run { [worker] in
      try await worker.purgeReceipt(
        receiver: receiver, capture: { $0.map { NativeRetainedCapture.capture($0) } })
    }
  }
  func close() async throws {
    try await NativeRetainedExecutor.run(cancellable: false) { [worker] in
      try await worker.close()
    }
  }
}

/// Success capture stays in worker admission. Immutable error getters are also off UI.
enum NativeRetainedExecutor {
  static func run<Value: Sendable>(
    cancellable: Bool = true, operation: @escaping @Sendable () async throws -> Value
  ) async throws -> Value {
    let task = Task.detached {
      do {
        if cancellable { try Task.checkCancellation() }
        return try await operation()
      } catch { throw NativeRetainedCapture.error(error) }
    }
    return try await withTaskCancellationHandler {
      try await task.value
    } onCancel: {
      if cancellable { task.cancel() }
    }
  }
}
