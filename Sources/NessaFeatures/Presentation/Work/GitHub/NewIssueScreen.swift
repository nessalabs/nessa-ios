import NessaDesignSystem
import SwiftUI

/// Writing a new issue, which then opens in its place.
struct NewIssueScreen: View {
  let context: WorkContext
  let repository: GitHubRepository
  let project: String?
  @State private var model: NewIssueModel
  @FocusState private var titleFocused: Bool

  init(context: WorkContext, repository: GitHubRepository, project: String?) {
    self.context = context
    self.repository = repository
    self.project = project
    _model = State(
      initialValue: NewIssueModel(
        port: context.work.github,
        key: GitHubReads.Home(gateway: context.gateway, repository: repository)))
  }

  var body: some View {
    WorkScreen(title: "New issue", detail: repository.name) {
      ScrollView {
        VStack(alignment: .leading, spacing: NessaSpacing.sm) {
          TextField("Title", text: $model.draft.title, axis: .vertical)
            .font(WorkStyle.heading)
            .focused($titleFocused)
          TextField("What should change?", text: $model.draft.text, axis: .vertical)
            .font(WorkStyle.body)
            .frame(minHeight: GitHubStyle.writingHeight, alignment: .topLeading)
        }
        .foregroundStyle(WorkStyle.ink)
        .disabled(model.creating)
        .padding(WorkStyle.horizontal)
      }
      .scrollDismissesKeyboard(.interactively)
      .messagesScrollEdges()
    } foot: {
      VStack(spacing: NessaSpacing.xs) {
        if let failure = model.failure {
          Text(failure).font(WorkStyle.rowDetail).foregroundStyle(WorkStyle.removedInk)
        }
        Button(model.creating ? "Creating" : "Create issue") { Task { await create() } }
          .buttonStyle(WorkButtonStyle(primary: true))
          .disabled(!model.ready || !context.store.connected)
      }
      .workFoot()
    }
    .onAppear { titleFocused = true }
  }

  private func create() async {
    guard let made = await model.create() else { return }
    context.replace(.issue(made.item, project: project))
  }
}
