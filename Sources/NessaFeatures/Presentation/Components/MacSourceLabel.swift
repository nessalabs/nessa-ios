import NessaDesignSystem
import SwiftUI

/// Quiet trailing label naming which Mac owns a row when two or more Macs are present.
struct MacSourceLabel: View {
  let name: String

  var body: some View {
    Text(name)
      .font(MessagesStyle.caption)
      .foregroundStyle(MessagesStyle.secondary)
      .lineLimit(1)
      .truncationMode(.tail)
      .layoutPriority(-1)
  }
}

/// Per-computer header with its kind icon and optional non-connected status text,
/// shown above a computer's project or task group when two or more computers are present.
struct MacGroupHeader: View {
  let computer: Computer
  var horizontalPadding: CGFloat = NessaSpacing.sm

  var body: some View {
    HStack(spacing: NessaSpacing.xs) {
      Image(systemName: computer.kind.symbolName)
        .font(MessagesStyle.caption)
        .foregroundStyle(MessagesStyle.secondary)
        .accessibilityHidden(true)
      Text(computer.label)
        .font(MessagesStyle.caption)
        .foregroundStyle(MessagesStyle.secondary)
        .lineLimit(1)
        .truncationMode(.tail)
      if let statusText = ComputerDisplay.nonConnectedStatus(computer.status) {
        Spacer(minLength: NessaSpacing.xs)
        Text(statusText)
          .font(MessagesStyle.caption)
          .foregroundStyle(MessagesStyle.secondary)
          .lineLimit(1)
      }
    }
    .padding(.horizontal, horizontalPadding)
    .padding(.top, NessaSpacing.sm)
    .padding(.bottom, NessaSpacing.xxs)
    .accessibilityElement(children: .combine)
    .accessibilityLabel("\(computer.label), \(DeviceStatus.label(computer.status))")
    .accessibilityAddTraits(.isHeader)
  }
}
