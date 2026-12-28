import Foundation

/// What is said about a handoff.
enum HandoffCopy {
  /// The offer's own title, what this computer calls the chat, or whom it is shared with.
  static func title(_ handoff: Handoff, chatName: String?) -> String {
    handoff.title ?? chatName
      ?? "Chat \(handoff.side == .given ? "with" : "from") \(handoff.person)"
  }

  /// One line under the name in the list.
  static func detail(_ handoff: Handoff) -> String {
    handoff.offered
      ? [handoff.person, size(handoff)].compactMap(\.self).joined(separator: ", ")
      : standing(handoff)
  }

  static func size(_ handoff: Handoff) -> String? {
    handoff.bytes.map { $0.formatted(.byteCount(style: .file)) }
  }

  /// How far it is.
  static func standing(_ handoff: Handoff) -> String {
    switch handoff.stage {
    case .asked: handoff.offered ? "From \(handoff.person)" : "Waiting for \(handoff.person)"
    case .theirs: "\(handoff.person) has it now"
    case .returning: handoff.stuck ? "Didn’t come back" : "Coming back…"
    case .arriving: "Opening…"
    case .here: "From \(handoff.person)"
    case .over: "Back with \(handoff.person)"
    }
  }

  static func from(_ handoff: Handoff, now: Date = .now) -> String {
    guard let atMs = handoff.atMs else { return standing(handoff) }
    let date = Date(timeIntervalSince1970: atMs / 1000)
    let age =
      now.timeIntervalSince(date) < 60
      ? "just now"
      : Date.RelativeFormatStyle(presentation: .named, unitsStyle: .wide).format(date)
    return "\(standing(handoff)), \(age)"
  }

  /// The computer's words as a sentence of its own. One that starts with the person's username
  /// keeps it as it is written.
  static func sentence(_ words: String, about person: String) -> String {
    let trimmed = words.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let first = trimmed.first, let last = trimmed.last else { return "" }
    let start = trimmed.hasPrefix(person) ? String(first) : first.uppercased()
    return start + trimmed.dropFirst() + (".!?…".contains(last) ? "" : ".")
  }

  /// A username as it is asked for: people often type the @ before it.
  static func username(_ typed: String) -> String {
    let trimmed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.hasPrefix("@") ? String(trimmed.dropFirst()) : trimmed
  }

  private static let stillWorking = "Your computer is still working on it."

  static func failure(_ error: any Error) -> String {
    // The computer goes on by itself, so this is no reason to ask again.
    if case NessaGatewayError.timeout = error { return stillWorking }
    if NativeProductLinkFailure.kind(error) == .timedOut { return stillWorking }
    let reason = WorkCopy.reason(error)
    return reason == WorkCopy.failed ? "That didn’t work. Try again." : reason
  }
}
