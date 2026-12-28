import SwiftUI

/// The screen of one place. The only list of which screen shows which place.
struct ProjectPlaceView: View {
  let place: ProjectPlace
  let context: WorkContext

  var body: some View {
    switch place {
    case .changes(let chat): ChangesScreen(context: context, chat: chat)
    case .changedFile(let chat, let path):
      ChangedFileScreen(context: context, chat: chat, path: path)
    case .file(let project, let path, let line):
      FileScreen(context: context, project: project, path: path, line: line)
    case .pull(let item): PullScreen(context: context, item: item)
    case .issue(let item): IssueScreen(context: context, item: item)
    case .artifact(let id): ArtifactScreen(context: context, id: id)
    case .terminal(let id): TerminalScreen(context: context, id: id)
    case .page(let project, let address):
      BrowserScreen(context: context, project: project, address: address)
    case .handoff(let id): HandoffScreen(context: context, id: id)
    case .newChat(let project): NewChatScreen(context: context, project: project)
    }
  }
}
