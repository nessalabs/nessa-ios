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

/// Per-Mac header with a live presence dot, shown above a computer's project group
/// when two or more Macs are present.
struct MacGroupHeader: View {
  let computer: Computer

  var body: some View {
    HStack(spacing: NessaSpacing.xs) {
      NessaPresenceDot(DeviceStatus.presence(computer.status))
      Text(computer.label)
        .font(MessagesStyle.caption)
        .foregroundStyle(MessagesStyle.secondary)
        .lineLimit(1)
        .truncationMode(.tail)
    }
    .padding(.horizontal, NessaSpacing.sm)
    .padding(.top, NessaSpacing.sm)
    .padding(.bottom, NessaSpacing.xxs)
    .accessibilityElement(children: .combine)
    .accessibilityLabel("\(computer.label), \(DeviceStatus.label(computer.status))")
    .accessibilityAddTraits(.isHeader)
  }
}
