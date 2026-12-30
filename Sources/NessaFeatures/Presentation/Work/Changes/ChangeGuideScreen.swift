import NessaDesignSystem
import SwiftUI

/// The code the guide's open page is about, beside the guide's words on an opened Duo. Alone, on
/// a Duo folded meanwhile, it has the words too.
struct ChangeGuideScreen: View {
  private let context: WorkContext
  private let chat: String
  @State private var review: ChangeReview
  @Environment(\.nessaScreenPlacement) private var column
  @Environment(\.nessaColumnChrome) private var chrome

  init(context: WorkContext, chat: String) {
    self.context = context
    self.chat = chat
    _review = State(
      initialValue: context.reviews.review(
        of: chat, on: context.gateway.rawValue, port: context.work.changes))
  }

  var body: some View {
    WorkScreen(title: title, detail: detail) {
      if let guide = review.guide, let list = review.list {
        ChangeGuideView(
          review: review, guide: guide, list: list, showing: column == .alone ? .everything : .code
        ) { context.open(.changedFile(chat: chat, path: $0.path)) }
      } else if review.list != nil {
        WorkNotice("There is no guide to these changes anymore")
      } else if let failure = review.failure {
        WorkNotice(
          ChangesCopy.reason(failure), action: ("Try again", { Task { await review.refresh() } }))
      } else {
        LoadedView(state: Loaded<Int>.loading, retry: {}) { _ in EmptyView() }
      }
    } foot: {
      if review.guide != nil {
        ReviewFoot(context: context, review: review, onward: onward)
      }
    }
    .follows(review, in: context)
  }

  /// The page whose code is shown.
  private var page: GuidePages.Page? {
    review.guide.map { guide in
      let pages = GuidePages(guide)
      let open = pages[review.guidePage]
      return column == .alone ? open : pages.code(beside: open)
    }
  }
  private var title: String {
    // Alone the page's own words stand under it.
    guard column != .alone, let guide = review.guide, let page else { return "Guide" }
    return GuidePages(guide).name(page, of: guide).short
  }
  private var detail: String? {
    guard let guide = review.guide, let list = review.list, let page else { return nil }
    let files = GuidePages(guide).groups(page, of: guide, in: list).flatMap(\.files).count
    return files == 0 ? nil : files == 1 ? "1 file" : "\(files) files"
  }
  /// The words beside the code lead on; without them the code does.
  private var onward: (title: String, run: () -> Void)? {
    guard column == .alone || chrome.wide, let guide = review.guide, let page else { return nil }
    let pages = GuidePages(guide)
    guard let index = pages.pages.firstIndex(of: page), let title = pages.onward(from: index)
    else { return nil }
    return (title, { review.guidePage = index + 1 })
  }
}
