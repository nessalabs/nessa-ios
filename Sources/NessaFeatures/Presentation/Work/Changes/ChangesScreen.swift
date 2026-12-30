import NessaDesignSystem
import SwiftUI

/// A chat’s changed files, and the agent’s guide through them.
struct ChangesScreen: View {
  private let context: WorkContext
  private let chat: String
  @State private var review: ChangeReview
  @Environment(\.nessaScreenPlacement) private var column

  init(context: WorkContext, chat: String) {
    self.context = context
    self.chat = chat
    _review = State(
      initialValue: context.reviews.review(
        of: chat, on: context.gateway.rawValue, port: context.work.changes))
  }

  var body: some View {
    WorkScreen(title: "Changes", detail: detail, actions: actions) {
      LoadedView(state: state, retry: { Task { await review.refresh() } }) { list in
        if let empty = ChangesCopy.empty(list) {
          WorkNotice(empty, action: ("Read again", { Task { await review.refresh() } }))
        } else {
          pages(of: list)
        }
      }
    } foot: {
      if review.list?.files.isEmpty == false { foot }
    }
    .follows(review, in: context)
    .onChange(of: reading, initial: true) { old, new in
      if new.ready, !context.opened || old.ready && old != new { openBeside() }
    }
  }

  /// What is read from the list: its files, or a page of the guide.
  private struct Reading: Equatable {
    let ready: Bool
    let guidePage: Int?
  }
  private var reading: Reading {
    Reading(
      ready: column == .list && review.list?.files.isEmpty == false,
      guidePage: review.showsGuide && review.guide != nil ? review.guidePage : nil)
  }

  /// On an opened Duo the code is read beside the list, where the chat stood: what the guide's
  /// page is about, or the first file to review.
  private func openBeside() {
    if reading.guidePage != nil {
      showGuideCode()
    } else if let file = review.order.start(review.reviewed) {
      open(file.path)
    }
  }
  private func showGuideCode() {
    let place = ProjectPlace.changeGuide(chat: chat)
    if context.shown != place { context.open(place) }
  }

  private var state: Loaded<ChangeList> {
    if let list = review.list { return .ready(list) }
    if let failure = review.failure { return .failed(ChangesCopy.reason(failure)) }
    return .loading
  }
  private var progress: String { "\(review.reviewedCount) of \(review.order.files.count) reviewed" }
  private var detail: String? {
    column == .list && review.list?.files.isEmpty == false
      ? progress : ChangesCopy.compared(review.list)
  }

  private func pages(of list: ChangeList) -> some View {
    VStack(spacing: 0) {
      heading(list)
        .padding(.horizontal, WorkStyle.rowInset + NessaSpacing.xs)
      if review.showsGuide, let guide = review.guide {
        if column == .list {
          ChangeGuideView(review: review, guide: guide, list: list, showing: .words) { file in
            review.guideSpot = file
            showGuideCode()
          }
        } else {
          ChangeGuideView(review: review, guide: guide, list: list) { open($0.path) }
        }
      } else {
        ChangedFilesList(review: review, list: list, shown: shown, open: open)
      }
    }
  }

  /// One line where it fits; the numbers go under the names where the text is large.
  private func heading(_ list: ChangeList) -> some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: NessaSpacing.sm) {
        tabs
        Spacer(minLength: 0)
        summary(list)
      }
      VStack(alignment: .leading, spacing: 0) {
        tabs
        summary(list)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .frame(minHeight: WorkStyle.tabHeight)
  }

  @ViewBuilder private var tabs: some View {
    if review.guide != nil {
      ReviewTabs(showsGuide: Bindable(review).showsGuide)
    }
  }

  @ViewBuilder private func summary(_ list: ChangeList) -> some View {
    if review.showsGuide, let guide = review.guide {
      GuidePageMenu(guide: guide, page: Bindable(review).guidePage)
    } else {
      HStack(spacing: NessaSpacing.xs) {
        if column != .list {
          Text(progress).foregroundStyle(WorkStyle.quietInk).monospacedDigit()
            .contentTransition(.numericText())
        }
        WorkCounts(additions: list.additions, deletions: list.deletions)
      }
      .font(WorkStyle.rowDetail)
      .lineLimit(1)
    }
  }

  private var shown: String? {
    guard case .changedFile(chat, let path) = context.shown else { return nil }
    return path
  }
  private func open(_ path: String) { context.open(.changedFile(chat: chat, path: path)) }

  @ViewBuilder private var foot: some View {
    if review.showsGuide, let guide = review.guide {
      let last = review.guidePage >= GuidePages(guide).count - 1
      let next: (title: String, run: () -> Void) = (
        last ? "Files" : review.guidePage == 0 ? "Start" : "Next part",
        { if last { review.showsGuide = false } else { review.guidePage += 1 } }
      )
      if column == .list {
        Button(next.title, action: next.run).buttonStyle(WorkButtonStyle(primary: true)).workFoot()
      } else {
        ReviewFoot(context: context, review: review, onward: next)
      }
    } else if column != .list {
      ReviewFoot(context: context, review: review, onward: onward)
    }
  }

  private var onward: (title: String, run: () -> Void)? {
    review.order.firstOpen(review.reviewed).map { file in
      (review.reviewedCount == 0 ? "Review" : "Continue", { open(file.path) })
    }
  }

  private var actions: [NessaAction] {
    guard review.list?.files.isEmpty == false else { return [] }
    let all = review.reviewedCount == review.order.files.count
    return [
      NessaAction(
        "More", icon: .more,
        menu: [
          NessaAction(all ? "Mark all as not reviewed" : "Mark all as reviewed", icon: .check) {
            review.mark(review.order.files, reviewed: !all)
          },
          NessaAction("Read again", icon: .reload) { Task { await review.refresh() } },
        ])
    ]
  }
}

/// The changed files by folder, each with its mark and what it adds and removes.
private struct ChangedFilesList: View {
  let review: ChangeReview
  let list: ChangeList
  let shown: String?
  let open: (String) -> Void

  var body: some View {
    ScrollView {
      LazyVStack(spacing: 0) {
        ForEach(review.order.folders) { folder in
          WorkGroupTitle(folder.path.isEmpty ? list.repository ?? "Top folder" : folder.path)
          ForEach(folder.files) { file in
            ChangedFileRow(
              file: file, reviewed: review.reviewed(file), chosen: file.path == shown,
              mark: { review.mark([file], reviewed: !review.reviewed(file)) },
              open: { open(file.path) })
          }
        }
        if list.truncated {
          Text("More files changed than can be shown here.")
            .font(WorkStyle.group).foregroundStyle(WorkStyle.faintInk)
            .padding(NessaSpacing.md)
        }
      }
      .padding(.horizontal, NessaSpacing.xs)
      .padding(.bottom, NessaSpacing.xs)
    }
    .messagesScrollEdges()
    .refreshable { await review.refresh() }
  }
}

private struct ChangedFileRow: View {
  let file: ChangedFile
  let reviewed: Bool
  let chosen: Bool
  let mark: () -> Void
  let open: () -> Void
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    HStack(spacing: 0) {
      Button {
        withAnimation(reduceMotion ? nil : NessaMotion.morph, mark)
      } label: {
        ReviewedMark(reviewed)
          .padding(.leading, WorkStyle.rowInset)
          .padding(.trailing, NessaSpacing.sm)
          .frame(minHeight: ReviewStyle.rowHeight)
          .contentShape(Rectangle())
      }
      .buttonStyle(.nessaPress)
      .accessibilityLabel("\(file.name) reviewed")
      .accessibilityAddTraits(reviewed ? [.isToggle, .isSelected] : .isToggle)
      Button(action: open) {
        HStack(spacing: NessaSpacing.sm) {
          Text(file.name)
            .font(ReviewStyle.rowTitle)
            .foregroundStyle(reviewed ? WorkStyle.quietInk : WorkStyle.ink)
            .lineLimit(1)
            .truncationMode(.middle)
            .frame(maxWidth: .infinity, alignment: .leading)
          WorkCounts(additions: file.additions, deletions: file.deletions)
            .font(WorkStyle.rowDetail)
            .fixedSize()
        }
        .padding(.trailing, WorkStyle.rowInset)
        .frame(minHeight: ReviewStyle.rowHeight)
        .contentShape(Rectangle())
      }
      .buttonStyle(.nessaPress)
      .accessibilityLabel(spoken)
      .accessibilityAddTraits(chosen ? .isSelected : [])
    }
    .background(
      chosen ? WorkStyle.chosenFill : .clear,
      in: RoundedRectangle(cornerRadius: WorkStyle.rowRadius, style: .continuous)
    )
    .sensoryFeedback(.selection, trigger: reviewed)
  }

  private var spoken: String {
    let what =
      switch file.status {
      case .added: "new"
      case .deleted: "deleted"
      case .renamed: "moved"
      case .modified, .submodule: "changed"
      }
    return "\(file.name), \(what), \(file.additions) lines added, \(file.deletions) removed"
  }
}
