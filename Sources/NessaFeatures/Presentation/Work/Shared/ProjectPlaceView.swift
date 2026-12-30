import SwiftUI

/// The screen of one place. The only list of which screen shows which place.
struct ProjectPlaceView: View {
  let place: ProjectPlace
  let context: WorkContext

  var body: some View {
    switch place {
    case .changes(let chat): ChangesScreen(context: context, chat: chat)
    case .changeGuide(let chat): ChangeGuideScreen(context: context, chat: chat)
    case .changedFile(let chat, let path):
      ChangedFileScreen(context: context, chat: chat, path: path)
    case .changeNotes(let chat): ChangeNotesScreen(context: context, chat: chat)
    case .question(let chat, let review):
      QuestionScreen(context: context, chat: chat, review: review)
    case .file(let project, let path, let line):
      FileScreen(context: context, project: project, path: path, line: line)
    case .pull(let item, let project):
      PullScreen(context: context, item: item, project: project)
    case .pullFiles(let item): PullFilesScreen(context: context, item: item)
    case .pullFile(let item, let path): PullFileScreen(context: context, item: item, path: path)
    case .issue(let item, let project):
      IssueScreen(context: context, item: item, project: project)
    case .newIssue(let repository, let project):
      NewIssueScreen(context: context, repository: repository, project: project)
    case .artifact(let id, let chat): ArtifactScreen(context: context, id: id, chat: chat)
    case .terminal(let id): TerminalScreen(context: context, id: id)
    case .page(let project, let address):
      BrowserScreen(context: context, project: project, address: address)
    case .handoff(let id, let project):
      HandoffScreen(context: context, id: id, project: project)
    // A sheet of its own over whatever is open (`AppNavigation.newChat`).
    case .newChat: EmptyView()
    }
  }
}
