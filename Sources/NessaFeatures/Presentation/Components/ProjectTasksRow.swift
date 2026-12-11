import NessaDesignSystem
import SwiftUI

/// A compact line at the top of a project's page that opens its tasks, with how many are active
/// (to do, working or in review), as the list's Active tab counts them.
struct ProjectTasksRow: View {
  let active: Int
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: NessaSpacing.sm) {
        NessaIcon(.tasks, size: MessagesStyle.rowIcon)
          .foregroundStyle(MessagesStyle.secondary)
        Text("Tasks").font(MessagesStyle.preview).foregroundStyle(MessagesStyle.foreground)
        Spacer(minLength: 0)
        if active > 0 {
          Text("\(active) active").font(MessagesStyle.preview).foregroundStyle(MessagesStyle.secondary)
        }
        Image(systemName: "chevron.right")
          .font(SettingsStyle.chevron)
          .foregroundStyle(SettingsStyle.chevronInk)
      }
      .padding(.horizontal, NessaSpacing.sm)
      .frame(height: MessagesStyle.controlHeight)
      .contentShape(Rectangle())
      .nessaCard()
    }
    .buttonStyle(.nessaPress)
    .accessibilityLabel(active > 0 ? "Tasks, \(active) active" : "Tasks")
  }
}
