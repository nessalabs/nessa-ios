import NessaDesignSystem
import SwiftUI

/// What every work screen gets: the computer it belongs to, that computer's chats and ports, and
/// the ways on. Screens never push routes or make adapters themselves.
@MainActor struct WorkContext {
  let gateway: GatewayID
  let store: MessagesViewModel
  let work: ProjectWork
  let outgoing: OutgoingMessagesViewModel
  let entry: GatewayEntryKey?
  /// The reviews of its chats' changes, which the list, a file and the notes share.
  let reviews: ChangeReviews
  let makeDictation: () -> DictationViewModel
  let open: (ProjectPlace) -> Void
  /// Shows a place instead of the open one, such as the next file; Back still leads to the list.
  let replace: (ProjectPlace) -> Void
  /// Opens a chat, or goes back to it when it is already open further back.
  let openChat: (String) -> Void
  /// Leaves the place, once what it showed is gone.
  let close: () -> Void
  /// The place open beside a list on an opened Duo, so the list lights its row.
  var shown: ProjectPlace? = nil
  /// Something opened from this list stands beside it, rather than what the list came from.
  var opened = false
  /// The computers this phone knows, and the same place on another of them.
  var computers: () -> [Computer] = { [] }
  var on: (GatewayID) -> WorkContext? = { _ in nil }

  /// What the person calls the computer this place belongs to.
  var computerName: String? { computers().first { $0.gatewayID == gateway }?.label }
}

/// What one of a project's pages gets. `active` is false while another page is shown: a page
/// reads and follows only while it is active.
@MainActor struct ProjectPageContext {
  let place: WorkContext
  let project: NessaChannel
  let active: Bool
}

/// Where a work screen stands: alone on a phone, or in one of an opened Duo's columns.
enum WorkColumn { case alone, list, detail }
private struct WorkColumnKey: EnvironmentKey { static let defaultValue = WorkColumn.alone }
extension EnvironmentValues {
  var workColumn: WorkColumn {
    get { self[WorkColumnKey.self] }
    set { self[WorkColumnKey.self] = newValue }
  }
}

private struct ListTitleWidthKey: EnvironmentKey { static let defaultValue: CGFloat? = nil }
extension EnvironmentValues {
  /// The widest a title grows in an opened Duo's list column; nil anywhere else.
  var listTitleWidth: CGFloat? {
    get { self[ListTitleWidthKey.self] }
    set { self[ListTitleWidthKey.self] = newValue }
  }
}

private struct ColumnActionsKey: EnvironmentKey {
  static var defaultValue: [WorkAction] { [] }
}
extension EnvironmentValues {
  /// What an opened Duo's column adds to the screen in it: one step back, and showing the
  /// sidebar. A `WorkScreen` in the detail column puts them first on its right edge; every other
  /// screen has them in its bar.
  var columnActions: [WorkAction] {
    get { self[ColumnActionsKey.self] }
    set { self[ColumnActionsKey.self] = newValue }
  }
}

/// One read of something, as a screen shows it.
enum Loaded<Value> {
  case loading
  case ready(Value)
  case failed(String)

  var value: Value? {
    if case .ready(let value) = self { return value }
    return nil
  }
}

enum WorkCopy {
  static let notOffered = "Update Nessa on your computer to see this here."
  static let notConnected = "Connect to your computer to see this."
  static let failed = "Couldn’t load this. Try again."

  /// A failure in the person's words; a screen with better words for a code says those instead.
  static func reason(_ error: any Error) -> String {
    if error as? WorkRefusal == .notOffered { return notOffered }
    if let error = error as? NessaGatewayError, case .disconnected = error { return notConnected }
    return failed
  }
}

/// Shows a read's three states the same way everywhere: nothing for a moment, then a spinner;
/// what went wrong with a way to try again; or the content.
struct LoadedView<Value, Content: View>: View {
  let state: Loaded<Value>
  let retry: () -> Void
  @ViewBuilder let content: (Value) -> Content
  var body: some View {
    switch state {
    case .loading:
      ProgressView().tint(WorkStyle.quietInk)
        .nessaEntrance(delay: NessaMotion.slow)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    case .failed(let reason):
      WorkNotice(reason, action: ("Try again", retry))
    case .ready(let value):
      content(value)
    }
  }
}
