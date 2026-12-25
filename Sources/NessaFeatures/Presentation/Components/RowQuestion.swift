import SwiftUI

extension View {
  /// Asks about `item` before acting on it, from the row that shows it: the system points the
  /// question at the view it is attached to, so a question on the whole page points at
  /// whichever row is in the middle.
  func question<Item: Identifiable, Actions: View>(
    about item: Item, asking: Binding<Item?>, title: String, message: String,
    @ViewBuilder actions: @escaping () -> Actions
  ) -> some View {
    confirmationDialog(
      title, isPresented: RowQuestion.isAsked(about: item, asking: asking),
      titleVisibility: .visible, actions: actions, message: { Text(message) })
  }
}

enum RowQuestion {
  /// Whether `item` is the one being asked about. Closing its question never closes that of
  /// another row, asked in the meantime.
  static func isAsked<Item: Identifiable>(about item: Item, asking: Binding<Item?>) -> Binding<Bool> {
    Binding(
      get: { asking.wrappedValue?.id == item.id },
      set: { asked in
        if !asked, asking.wrappedValue?.id == item.id { asking.wrappedValue = nil }
      })
  }
}
