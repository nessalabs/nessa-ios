import NessaDesignSystem
import SwiftUI

#if os(iOS)
  import UIKit
#else
  import AppKit
#endif

struct MessageBubble: View {
  let text: String
  let outgoing: Bool
  var onReply: (() -> Void)? = nil
  var reaction: String? = nil
  var onReact: ((String) -> Void)? = nil
  var body: some View {
    HStack(alignment: .bottom, spacing: 0) {
      if outgoing { Spacer(minLength: MessagesStyle.bubbleGutter) }
      TextMessageContent(text: text, outgoing: outgoing, selectable: onReact == nil)
        .messageReaction(
          reaction: reaction, outgoing: outgoing, onReact: onReact,
          onCopy: { MessageClipboard.copy(text) }, onReply: onReply, shareText: text,
          preview: AnyView(TextMessageContent(text: text, outgoing: outgoing, selectable: false)))
      // An agent's reply may take the whole width: its lists and code need it.
      if !outgoing { Spacer(minLength: 0) }
    }
  }
}

private struct TextMessageContent: View {
  let text: String
  let outgoing: Bool
  let selectable: Bool
  var body: some View {
    // An agent writes markdown with headings and lists; a person's own text stays inline.
    Group {
      if outgoing { Text(.init(text)) } else { MessageMarkdown(text) }
    }
      .font(MessagesStyle.body)
      .foregroundStyle(outgoing ? MessagesStyle.outgoingInk : MessagesStyle.foreground)
      .tint(outgoing ? MessagesStyle.outgoingInk : MessagesStyle.link)
      .nessaTextSelection(enabled: selectable)
      .padding(.horizontal, MessagesStyle.bubbleHorizontalInset)
      .padding(.vertical, MessagesStyle.bubbleInset)
      .messageBubbleSurface(outgoing: outgoing)
  }
}

extension View {
  @ViewBuilder fileprivate func nessaTextSelection(enabled: Bool) -> some View {
    if enabled { self.textSelection(.enabled) } else { self.textSelection(.disabled) }
  }
}

/// The system pasteboard, on either platform.
enum MessageClipboard {
  static func copy(_ text: String) {
    #if os(iOS)
      UIPasteboard.general.string = text
    #else
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(text, forType: .string)
    #endif
  }
}
