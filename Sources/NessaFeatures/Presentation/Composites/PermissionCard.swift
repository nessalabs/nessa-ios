import NessaDesignSystem
import SwiftUI

/// A waiting permission review, answered in place: what it asks, the exact request, and its
/// options as buttons. In a chat it stands alone; in the Agents view it also names the chat
/// it waits in, and that name opens the chat.
struct PermissionCard: View {
  /// The chat it waits in, its channel (nil in the default one), optional Mac label when 2+ Macs
  /// are present, and how to open it.
  struct Source {
    let chatName: String
    let channelName: String?
    var macName: String? = nil
    let onOpen: () -> Void
  }
  let permission: NessaPermission
  var source: Source? = nil
  let onAnswer: (NessaPermission.Option) async -> DecisionAnswer
  @State private var sending: NessaPermission.Option?
  @State private var failure: String?

  var body: some View {
    let card = RoundedRectangle(cornerRadius: MessagesStyle.permissionCardRadius, style: .continuous)
    VStack(alignment: .leading, spacing: MessagesStyle.permissionCardGap) {
      if let source {
        Button(action: source.onOpen) {
          VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
            HStack(spacing: NessaSpacing.xs) {
              Text(source.chatName).font(MessagesStyle.sidebarRow.weight(.semibold))
                .lineLimit(1)
              Spacer(minLength: 0)
              if let channelName = source.channelName {
                Text(channelName).font(MessagesStyle.preview)
                  .foregroundStyle(MessagesStyle.secondary).lineLimit(1)
              }
              if let macName = source.macName {
                MacSourceLabel(name: macName)
              }
            }
            Text(permission.title).font(MessagesStyle.preview)
              .foregroundStyle(MessagesStyle.secondary).lineLimit(2)
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.nessaPress)
      } else {
        Text(permission.title).font(MessagesStyle.sidebarRow.weight(.semibold)).lineLimit(2)
          .accessibilityAddTraits(.isHeader)
      }
      // The exact request, never a summary of it: what is allowed is what is shown.
      Text(permission.argumentsJson).font(NessaType.mono).lineSpacing(MessagesStyle.permissionRequestLineSpacing)
        .lineLimit(source == nil ? nil : MessagesStyle.permissionRequestLines).truncationMode(.tail)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, NessaSpacing.sm).padding(.vertical, NessaSpacing.sm)
        .background(
          MessagesStyle.permissionRequestFill,
          in: RoundedRectangle(cornerRadius: MessagesStyle.permissionRequestRadius, style: .continuous))
      // Sleek full-width horizontal button rows: primary option on top,
      // alternatives and refusals neatly stacked below with generous padding.
      VStack(spacing: NessaSpacing.xs) {
        ForEach(ordered) { option in
          let primary = option.id == brightest?.id
          Button { answer(option) } label: {
            Text(sending?.id == option.id ? "Sending…" : option.label)
              .font(NessaDocumentStyle.body.weight(primary ? .semibold : .medium))
              .lineLimit(1)
              .truncationMode(.tail)
              .padding(.horizontal, NessaSpacing.md)
              .frame(maxWidth: .infinity)
              .frame(minHeight: MessagesStyle.permissionButtonHeight)
              .foregroundStyle(primary ? MessagesStyle.background : MessagesStyle.foreground)
              .background(primary ? MessagesStyle.foreground : NessaColor.muted, in: Capsule())
          }
          .buttonStyle(.nessaPress)
        }
      }
      .disabled(sending != nil)
      .padding(.top, NessaSpacing.xxs)
    }
    .padding(.horizontal, MessagesStyle.permissionCardInset)
    .padding(.top, MessagesStyle.permissionCardInset + NessaSpacing.xxs)
    .padding(.bottom, MessagesStyle.permissionCardInset)
    .background(MessagesStyle.incoming, in: card)
    .overlay(card.strokeBorder(NessaColor.hairline, lineWidth: 1))
    .answerFailureAlert($failure)
  }

  private func answer(_ option: NessaPermission.Option) {
    guard sending == nil else { return }
    sending = option
    Task {
      let answer = await onAnswer(option)
      sending = nil
      if case .failed(let words) = answer { failure = words }
    }
  }
}

extension View {
  /// Says that an answer didn't get through, over the review that still waits.
  func answerFailureAlert(_ failure: Binding<String?>) -> some View {
    alert(
      "Your answer wasn’t sent",
      isPresented: Binding(
        get: { failure.wrappedValue != nil }, set: { if !$0 { failure.wrappedValue = nil } })
    ) {
      Button("OK") { failure.wrappedValue = nil }
    } message: {
      Text(failure.wrappedValue ?? "")
    }
  }
}

extension PermissionCard {
  /// Allowing options first (primary on top), then refusals below.
  var ordered: [NessaPermission.Option] {
    permission.options.filter { $0.effect == "allow" }
      + permission.options.filter { $0.effect != "allow" }
  }
  /// The narrowest allowing answer is the bright one: the first the agent offered.
  var brightest: NessaPermission.Option? { permission.options.first { $0.effect == "allow" } }
}
