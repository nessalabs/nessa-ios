import NessaDesignSystem
import SwiftUI

#if os(iOS)
  import UIKit
#else
  import AppKit
#endif

/// One message: the person's own in a blue bubble, an agent's reply as plain words on the page.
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
          preview: AnyView(TextMessageContent(text: text, outgoing: outgoing, selectable: false, lifted: true)))
        // A reply's words start near the page's margin, not where a bubble would put them.
        .padding(.horizontal, outgoing ? 0 : -NessaSpacing.sm)
      // An agent's reply may take the whole width: its lists and code need it.
      if !outgoing { Spacer(minLength: 0) }
    }
  }
}

private struct TextMessageContent: View {
  let text: String
  let outgoing: Bool
  let selectable: Bool
  /// Raised over the chat with its menu, where a reply needs a ground too.
  var lifted = false
  var body: some View {
    // An agent writes markdown with headings and lists; a person's own text stays inline.
    Group {
      if outgoing { ChatText(MarkdownBlocks.inline(text)) } else { MessageMarkdown(text) }
    }
      .font(MessagesStyle.body)
      .foregroundStyle(outgoing ? MessagesStyle.outgoingInk : MessagesStyle.foreground)
      .tint(outgoing ? MessagesStyle.outgoingInk : MessagesStyle.link)
      .nessaTextSelection(enabled: selectable)
      .padding(.horizontal, MessagesStyle.bubbleHorizontalInset)
      .padding(.vertical, MessagesStyle.bubbleInset)
      .background {
        if outgoing || lifted { Color.clear.messageBubbleSurface(outgoing: outgoing) }
      }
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
