import NessaDesignSystem
import SwiftUI

/// Which chats words can name: those of the gateway they were written on.
struct ChatNames: Equatable {
  let store: MessagesViewModel

  @MainActor func named(_ id: String) -> NamedChat? { store.namedChat(id) }

  static func == (one: Self, other: Self) -> Bool { one.store === other.store }
}

private struct ChatNamesKey: EnvironmentKey {
  static let defaultValue: ChatNames? = nil
}
extension EnvironmentValues {
  var chatNames: ChatNames? {
    get { self[ChatNamesKey.self] }
    set { self[ChatNamesKey.self] = newValue }
  }
}

extension View {
  /// Words in this view lead to the chats of `store` they name; `open` goes there. No address
  /// of Nessa's own ever reaches the browser.
  func leadsToChats(of store: MessagesViewModel?, open: @escaping (ChatAddress) -> Void)
    -> some View
  {
    environment(\.chatNames, store.map(ChatNames.init))
      .environment(
        \.openURL,
        OpenURLAction { url in
          guard ChatAddress.isOwn(url.absoluteString) else { return .systemAction }
          if let address = ChatAddress(url.absoluteString), store?.namedChat(address.chat) != nil {
            open(address)
          }
          return .handled
        })
  }
}

/// Words that may name chats. One named by its id shows as the chat's title of now, and words an
/// agent linked to a chat stay as written; both follow the chat's agent and open the chat. A chat
/// this person can't open leaves plain words.
struct ChatText: View {
  private let text: AttributedString
  @Environment(\.chatNames) private var chats
  @ScaledMetric private var tile: CGFloat

  /// `tile` is the size of an agent's tile in words of `style`.
  init(
    _ text: AttributedString, tile: CGFloat = NessaAgentTileStyle.inline,
    relativeTo style: Font.TextStyle = .body
  ) {
    self.text = text
    _tile = ScaledMetric(wrappedValue: tile, relativeTo: style)
  }

  var body: some View {
    if ChatWords.nameChats(text) {
      let read = self.pieces
      read.pieces.reduce(Text(verbatim: "")) { line, piece in
        switch piece {
        case .words(let words): line + Text(words)
        case .chat(let chat, let words):
          line + NessaAgentTile.inline(agent: chat.agent, size: tile) + Text(words)
        }
      }
      .modifier(FindsNamedChats(unknown: read.unknown))
    } else {
      Text(text)
    }
  }

  private var pieces: (pieces: [ChatWords.Piece], unknown: Bool) {
    var unknown = false
    let pieces = ChatWords.pieces(of: text) { id in
      let chat = chats?.named(id)
      if chat == nil { unknown = true }
      return chat
    }
    return (pieces, unknown)
  }
}

/// One quiet line about another chat, such as whose report this is.
struct ChatLine: View {
  let before: String
  let chat: String
  var after = ""
  @Environment(\.chatNames) private var chats

  var body: some View {
    let gone = chats?.named(chat) == nil
    let name = gone ? "a chat that’s gone" : chat
    ChatText(
      AttributedString(before + name + after), tile: NessaAgentTileStyle.inlineCaption,
      relativeTo: .caption
    )
      .font(MessagesStyle.caption)
      .foregroundStyle(MessagesStyle.secondary)
      .tint(MessagesStyle.foreground)
      .fixedSize(horizontal: false, vertical: true)
      .modifier(FindsNamedChats(unknown: gone))
  }
}

/// A chat named here may be archived, which no list says until those are read.
private struct FindsNamedChats: ViewModifier {
  let unknown: Bool
  @Environment(\.chatNames) private var chats

  func body(content: Content) -> some View {
    content.task(id: unknown && chats?.store.connected == true) {
      if unknown { chats?.store.findNamedChats() }
    }
  }
}

enum ChatWords {
  enum Piece: Equatable {
    case words(AttributedString)
    /// Words that lead to a chat.
    case chat(NamedChat, AttributedString)
  }

  /// A longer title would take the place of the words around it.
  static let longestTitle = 48

  /// Whether something in it can be opened.
  static func leads(_ text: AttributedString) -> Bool {
    nameChats(text) || text.runs.contains { $0.link != nil }
  }

  static func nameChats(_ text: AttributedString) -> Bool {
    text.runs.contains { run in
      if let link = run.link { return ChatAddress.isOwn(link.absoluteString) }
      return !ChatAddress.named(in: String(text[run.range].characters)).isEmpty
    }
  }

  static func pieces(
    of text: AttributedString, named: (String) -> NamedChat?
  ) -> [Piece] {
    var pieces: [Piece] = []
    func add(_ words: AttributedString) {
      guard !words.characters.isEmpty else { return }
      if case .words(let before) = pieces.last {
        pieces[pieces.count - 1] = .words(before + words)
      } else {
        pieces.append(.words(words))
      }
    }
    for (link, range) in text.runs[\.link] {
      var words = AttributedString(text[range])
      guard let link else {
        for run in words.runs {
          let said = String(words[run.range].characters)
          var at = said.startIndex
          for (range, address) in ChatAddress.named(in: said) {
            guard let chat = named(address.chat) else { continue }
            add(AttributedString(String(said[at..<range.lowerBound]), attributes: run.attributes))
            var title = AttributedString(short(chat.title), attributes: run.attributes)
            // A title is no code, even where the id stood in some.
            title.inlinePresentationIntent = title.inlinePresentationIntent?.subtracting(.code)
            pieces.append(.chat(chat, leading(title, to: address)))
            at = range.upperBound
          }
          add(AttributedString(String(said[at...]), attributes: run.attributes))
        }
        continue
      }
      guard ChatAddress.isOwn(link.absoluteString) else {
        add(words)
        continue
      }
      if let address = ChatAddress(link.absoluteString), let chat = named(address.chat) {
        pieces.append(.chat(chat, leading(words, to: address)))
      } else {
        words.link = nil
        add(words)
      }
    }
    return pieces
  }

  private static func leading(_ words: AttributedString, to address: ChatAddress)
    -> AttributedString
  {
    var words = words
    words.link = URL(string: address.text)
    words.swiftUI.underlineStyle = .single
    return words
  }

  private static func short(_ title: String) -> String {
    title.count <= longestTitle ? title : title.prefix(longestTitle - 1) + "…"
  }
}
