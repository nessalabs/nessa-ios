import SwiftUI

#if canImport(UIKit)
  import UIKit
#endif

extension View {
  /// Reads a list again when it is pulled down, with the system's spinner. It goes right on the
  /// scroll view or list, in place of `refreshable`.
  public func nessaPullToRefresh(_ refresh: @escaping () async -> Void) -> some View {
    modifier(PullToRefresh(refresh: refresh))
  }
}

/// A list made together with its navigation stack never gets the system's spinner, so there it is
/// made anew once the page stands. A pushed page comes to a stack that stands already.
private struct PullToRefresh: ViewModifier {
  let refresh: () async -> Void
  @Environment(\.nessaPushed) private var pushed
  @State private var stands = false

  func body(content: Content) -> some View {
    #if os(iOS)
      content.refreshable { await refresh() }
        .id(pushed || stands)
        .background {
          if !pushed {
            PageStanding { stands = true }.allowsHitTesting(false).accessibilityHidden(true)
          }
        }
    #else
      content.refreshable { await refresh() }
    #endif
  }
}

#if os(iOS)
  /// Says when the page has appeared on its stack, which `onAppear` and `task` are too early for.
  private struct PageStanding: UIViewControllerRepresentable {
    let action: () -> Void

    func makeUIViewController(context: Context) -> Controller { Controller(action: action) }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
      private let action: () -> Void

      init(action: @escaping () -> Void) {
        self.action = action
        super.init(nibName: nil, bundle: nil)
      }

      @available(*, unavailable)
      required init?(coder: NSCoder) { nil }

      override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        action()
      }
    }
  }
#endif
