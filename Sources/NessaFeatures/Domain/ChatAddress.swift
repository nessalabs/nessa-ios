import Foundation

/// Where an address of Nessa's own leads: a chat, or one message in it.
///
/// `nessa://session/<chat>`, with `/turn/<turn>` for the message that began a turn and `/reply`
/// after it for the agent's reply. The desktop writes and reads the same form.
public struct ChatAddress: Hashable, Sendable {
  public struct Turn: Hashable, Sendable {
    public let id: String
    public let reply: Bool
    public init(id: String, reply: Bool = false) {
      self.id = id
      self.reply = reply
    }
  }

  public let chat: String
  public let turn: Turn?

  public init(chat: String, turn: Turn? = nil) {
    self.chat = chat
    self.turn = turn
  }

  /// Nil for an address that names no place.
  public init?(_ text: String) {
    guard let start = Self.starts.first(where: { text.hasPrefix($0) }) else { return nil }
    let steps = text.dropFirst(start.count).split(separator: "/", omittingEmptySubsequences: false)
    guard let chat = steps.first, (1...128).contains(chat.utf8.count),
      chat.utf8.allSatisfy(Self.isPlain)
    else { return nil }
    self.chat = String(chat)
    switch steps.count {
    case 1: turn = nil
    case 3, 4:
      let written = steps[2]
      guard steps[1] == "turn", steps.count == 3 || steps[3] == "reply",
        (1...768).contains(written.utf8.count), written.utf8.allSatisfy(Self.isTurn),
        let id = String(written).removingPercentEncoding
      else { return nil }
      turn = Turn(id: id, reply: steps.count == 4)
    default: return nil
    }
  }

  public var text: String {
    let chat = "nessa://session/\(chat)"
    guard let turn else { return chat }
    let id = turn.id.addingPercentEncoding(withAllowedCharacters: Self.unescaped) ?? turn.id
    return "\(chat)/turn/\(id)\(turn.reply ? "/reply" : "")"
  }

  /// One of Nessa's own, whether or not it names a place. None of them is for the browser.
  public static func isOwn(_ address: String) -> Bool {
    address.drop(while: \.isWhitespace).lowercased().hasPrefix("nessa:")
  }

  /// The chats `text` names: each full chat id in it, with the address it stands in, if any.
  public static func named(in text: String) -> [(range: Range<String.Index>, address: ChatAddress)] {
    let bytes = Array(text.utf8)
    var found: [(range: Range<String.Index>, address: ChatAddress)] = []
    var at = 0
    var done = 0
    while at + idLength <= bytes.count {
      guard isID(bytes[at..<at + idLength]) else {
        at += 1
        continue
      }
      var range = at..<at + idLength
      var address = ChatAddress(chat: String(decoding: bytes[range], as: UTF8.self))
      let start = starts.lazy.map { range.lowerBound - $0.utf8.count }.first { start in
        start >= done && starts.contains(String(decoding: bytes[start..<range.lowerBound], as: UTF8.self))
      }
      if let start {
        var end = range.upperBound
        while end < bytes.count, isTurn(bytes[end]) || bytes[end] == UInt8(ascii: "/") { end += 1 }
        // Less a sentence's own full stop.
        while end > range.upperBound, bytes[end - 1] == UInt8(ascii: ".") { end -= 1 }
        let whole = ChatAddress(String(decoding: bytes[start..<end], as: UTF8.self))
        range = start..<(whole == nil ? range.upperBound : end)
        address = whole ?? address
      } else if range.lowerBound > done && isPlain(bytes[range.lowerBound - 1])
        || range.upperBound < bytes.count && isPlain(bytes[range.upperBound])
      {
        // Part of some longer name.
        at += 1
        continue
      }
      let utf8 = text.utf8
      found.append(
        (
          utf8.index(utf8.startIndex, offsetBy: range.lowerBound)
            ..< utf8.index(utf8.startIndex, offsetBy: range.upperBound), address
        ))
      at = range.upperBound
      done = at
    }
    return found
  }

  private static let starts = ["nessa://session/", "nessa:session/"]
  private static let idLength = 36
  /// What a turn's id keeps as it is; every other sign is escaped.
  private static let unescaped = CharacterSet(
    charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.~")

  private static func isID(_ bytes: ArraySlice<UInt8>) -> Bool {
    for (offset, byte) in bytes.enumerated() {
      if [8, 13, 18, 23].contains(offset) {
        guard byte == UInt8(ascii: "-") else { return false }
      } else {
        guard isHex(byte) else { return false }
      }
    }
    return true
  }
  private static func isHex(_ byte: UInt8) -> Bool {
    switch byte {
    case UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "a")...UInt8(ascii: "f"),
      UInt8(ascii: "A")...UInt8(ascii: "F"):
      true
    default: false
    }
  }
  private static func isPlain(_ byte: UInt8) -> Bool {
    switch byte {
    case UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "a")...UInt8(ascii: "z"),
      UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "_"), UInt8(ascii: "-"):
      true
    default: false
    }
  }
  private static func isTurn(_ byte: UInt8) -> Bool {
    isPlain(byte) || [UInt8(ascii: "."), UInt8(ascii: "~"), UInt8(ascii: "%")].contains(byte)
  }
}

/// A chat as words name it.
public struct NamedChat: Hashable, Sendable {
  public let id: String
  public let title: String
  public let agent: String?
  public init(id: String, title: String, agent: String?) {
    self.id = id
    self.title = title
    self.agent = agent
  }
}
