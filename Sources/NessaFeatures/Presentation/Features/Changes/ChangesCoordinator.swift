import NessaDesignSystem
import SwiftUI

/// Coordinator bridging ``ChangeReview`` to ``NessaChangesScreen``.
struct ChangesCoordinator: View {
  private let context: WorkContext
  private let chat: String
  private let onBack: (() -> Void)?

  @State private var review: ChangeReview
  @State private var selectedTab: ChangesTab = .files
  @State private var selectedFilePath: String?

  init(
    context: WorkContext,
    chat: String,
    onBack: (() -> Void)? = nil
  ) {
    self.context = context
    self.chat = chat
    self.onBack = onBack
    _review = State(
      initialValue: context.reviews.review(
        of: chat,
        on: context.gateway.rawValue,
        port: context.work.changes
      )
    )
  }

  var body: some View {
    NessaChangesScreen(
      values: makeValues(),
      selectedTab: $selectedTab,
      selectedFileCode: activeCodeBinding,
      onBack: onBack,
      onSelectFile: selectFile,
      onToggleReviewed: toggleReviewed,
      onRefresh: {
        Task { await review.refresh() }
      }
    )
    .task(id: chat) {
      await review.refreshIfOld()
    }
  }

  private func makeValues() -> ChangesScreenValues {
    let files: [ChangedFileValue] = review.order.files.map { file in
      ChangedFileValue(
        path: file.path,
        additions: file.additions,
        deletions: file.deletions,
        isReviewed: review.reviewed(file),
        isBinary: file.binary
      )
    }

    let guideSteps: [ChangeGuideStepValue] = (review.guide?.parts ?? []).map { part in
      ChangeGuideStepValue(
        id: part.id,
        title: part.title,
        explanation: part.text,
        filePaths: part.files.map(\.path)
      )
    }

    return ChangesScreenValues(
      title: "Changes",
      comparedLabel: ChangesCopy.compared(review.list),
      files: files,
      guideSteps: guideSteps,
      selectedFilePath: selectedFilePath,
      isLoading: review.list == nil && review.failure == nil,
      errorMessage: review.failure.map { ChangesCopy.reason($0) }
    )
  }

  private var activeCodeBinding: Binding<CodeDocument>? {
    guard let path = selectedFilePath, let code = review.code(of: path) else {
      return nil
    }
    return Binding(
      get: { review.code(of: path) ?? code },
      set: { review.setCode($0, of: path) }
    )
  }

  private func selectFile(_ path: String) {
    if selectedFilePath == path {
      selectedFilePath = nil
      return
    }
    selectedFilePath = path
    Task {
      await review.load(path)
    }
  }

  private func toggleReviewed(_ path: String) {
    guard let file = review.file(path) else { return }
    review.mark([file], reviewed: !review.reviewed(file))
  }
}
