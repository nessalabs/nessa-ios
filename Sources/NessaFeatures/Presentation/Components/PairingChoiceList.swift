import NessaDesignSystem
import SwiftUI

/// One Mac to pick while pairing: heard on this network, or listed by the
/// person's Nessa account.
struct PairingChoice: Identifiable, Equatable {
  let id: String
  let title: String
  /// A second line, such as the platform and when it was last seen.
  let detail: String?
}

/// The Macs to pick from while pairing, as rows of one card.
struct PairingChoiceList: View {
  let choices: [PairingChoice]
  let onPick: (PairingChoice) -> Void

  var body: some View {
    VStack(spacing: 0) {
      ForEach(Array(choices.enumerated()), id: \.element.id) { index, choice in
        if index > 0 {
          Rectangle().fill(NessaColor.hairline).frame(height: MessagesStyle.rowDivider)
            .padding(.leading, NessaSpacing.md)
        }
        Button { onPick(choice) } label: { row(choice) }
          .buttonStyle(.nessaPress)
          .accessibilityElement(children: .combine)
      }
    }
    .font(MessagesStyle.body).nessaCard()
  }

  private func row(_ choice: PairingChoice) -> some View {
    HStack(spacing: NessaSpacing.sm) {
      Image(systemName: "desktopcomputer")
        .foregroundStyle(NessaColor.accentInk)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
        Text(choice.title)
        if let detail = choice.detail {
          Text(detail).font(MessagesStyle.caption).foregroundStyle(MessagesStyle.secondary)
        }
      }
      Spacer()
      Image(systemName: "chevron.right").font(MessagesStyle.smallIcon)
        .foregroundStyle(MessagesStyle.separator)
        .accessibilityHidden(true)
    }
    .padding(.horizontal, NessaSpacing.md)
    .padding(.vertical, NessaSpacing.xs)
    .frame(maxWidth: .infinity, minHeight: MessagesStyle.controlHeight)
    .contentShape(Rectangle())
  }
}

/// A quiet text action under a pairing step: Cancel, Scan code instead.
struct PairingSecondaryButton: View {
  let title: String
  let action: () -> Void
  init(_ title: String, action: @escaping () -> Void) {
    self.title = title
    self.action = action
  }
  var body: some View {
    Button(title, action: action)
      .font(MessagesStyle.body)
      .foregroundStyle(MessagesStyle.secondary)
      .padding(.vertical, NessaSpacing.xs)
      .buttonStyle(.nessaPress)
  }
}

/// Why a pairing step stopped, with the one action that moves on from it.
struct PairingFailureCard: View {
  let message: String
  let action: String
  let onAction: () -> Void
  var body: some View {
    VStack(spacing: NessaSpacing.sm) {
      Text(message)
        .font(MessagesStyle.caption)
        .foregroundStyle(MessagesStyle.danger)
        .multilineTextAlignment(.center)
      Button(action, action: onAction)
        .buttonStyle(.nessaPrimary)
    }
    .padding(NessaSpacing.md)
    .frame(maxWidth: .infinity)
    .nessaCard()
  }
}
