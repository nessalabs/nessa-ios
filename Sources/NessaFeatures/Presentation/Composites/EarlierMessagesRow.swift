import NessaDesignSystem
import SwiftUI

/// The top of a chat: while messages before it can be read, a quiet sign that they are on
/// their way (they are read as the reader scrolls up), or a way to try again; and a note when
/// something before it can't be shown at all.
struct EarlierMessagesRow: View {
  let earlier: Bool
  let missing: Bool
  let connected: Bool
  let loading: Bool
  let failed: Bool
  let onLoad: () -> Void

  var body: some View {
    VStack(spacing: NessaSpacing.xs) {
      if earlier {
        if !connected {
          note("Showing recent messages")
        } else if failed {
          Button(action: onLoad) {
            Text("Couldn’t load earlier messages · Try again").font(MessagesStyle.caption)
              .foregroundStyle(MessagesStyle.secondary)
          }
          .buttonStyle(.plain)
        } else {
          ProgressView().controlSize(.small)
            .accessibilityLabel(loading ? "Loading earlier messages" : "Earlier messages")
        }
      }
      if missing { note("Some earlier messages can’t be shown") }
    }
  }

  private func note(_ text: String) -> some View {
    Text(text).font(MessagesStyle.caption).foregroundStyle(MessagesStyle.secondary)
  }
}

/// The one quiet line above a message the gateway is sending, or sent, again: where its tries
/// stand. Pressing it lists each different reason a try failed, once.
struct RetryCaptionLine: View {
  let caption: RetryCaption
  @State private var reasons = false

  var body: some View {
    VStack(alignment: .trailing, spacing: NessaSpacing.xxs) {
      Button {
        reasons.toggle()
      } label: {
        if caption.phase == .waiting && caption.at != nil {
          // Counts down to the gateway's next try.
          TimelineView(.periodic(from: .now, by: 1)) { context in
            line(caption.text(now: context.date))
          }
        } else {
          line(caption.text(now: Date()))
        }
      }
      .buttonStyle(.plain)
      .disabled(caption.errors.isEmpty)
      if reasons {
        ForEach(caption.errors, id: \.self) { reason in
          Text(reason).font(MessagesStyle.caption).foregroundStyle(MessagesStyle.secondary)
            .multilineTextAlignment(.trailing)
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .trailing)
  }

  private func line(_ text: String) -> some View {
    Text(text).font(MessagesStyle.caption).foregroundStyle(MessagesStyle.secondary)
      .monospacedDigit()
  }
}
