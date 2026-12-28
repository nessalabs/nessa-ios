import SwiftUI

#if canImport(UIKit)
  import UIKit
#endif

@MainActor public enum NessaKeyboard {
  /// Puts the keyboard away now, whichever field holds it. Clearing a SwiftUI focus binding only
  /// takes effect on the next update: an alert or a push in between records the field as the
  /// one to hand the keyboard back to, and the keyboard rises again over a screen with nothing
  /// to type in.
  public static func dismiss() {
    #if os(iOS)
      UIApplication.shared.sendAction(
        #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    #endif
  }
}

extension View {
  /// Puts the keyboard away each time `value` changes: a route pushed or popped, a sheet
  /// raised, a chat switched. A field that keeps its focus across such a change leaves the
  /// keyboard up over a screen it no longer belongs to, or brings it back on return.
  public func nessaDismissesKeyboard<Value: Equatable>(onChangeOf value: Value) -> some View {
    onChange(of: value) { _, _ in NessaKeyboard.dismiss() }
  }

  /// Puts the keyboard away as a drag here begins. The scroll view's own way does it inside the
  /// scroll, where the page takes its new height at once and the keyboard follows; asked for a
  /// turn later, both go down together.
  public func nessaDragDismissesKeyboard() -> some View { modifier(DragDismissesKeyboard()) }

  /// Tracks whether the software keyboard is currently shown on iOS.
  public func nessaTracksKeyboardVisibility(_ visible: Binding<Bool>) -> some View {
    #if os(iOS)
      self
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
          visible.wrappedValue = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
          visible.wrappedValue = false
        }
    #else
      self
    #endif
  }
}

private struct DragDismissesKeyboard: ViewModifier {
  @GestureState private var dragging = false

  func body(content: Content) -> some View {
    #if os(iOS)
      content
        .scrollDismissesKeyboard(.never)
        .simultaneousGesture(
          DragGesture(minimumDistance: 12).updating($dragging) { _, dragging, _ in dragging = true }
        )
        .onChange(of: dragging) { _, began in
          if began { Task { NessaKeyboard.dismiss() } }
        }
    #else
      content
    #endif
  }
}
