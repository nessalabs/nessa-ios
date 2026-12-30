import NessaDesignSystem
import SwiftUI

/// The guide's pages in reading order: what the change is, its parts, and the smaller changes.
struct GuidePages {
  enum Page: Hashable {
    case overview
    case part(Int)
    case smaller
  }
  let pages: [Page]

  init(_ guide: ChangeGuide) {
    pages =
      [.overview] + guide.parts.indices.map(Page.part) + (guide.smaller == nil ? [] : [.smaller])
  }
  var count: Int { pages.count }
  subscript(_ index: Int) -> Page { pages[min(max(index, 0), pages.count - 1)] }

  /// A page's place in few words, and what it is about.
  func name(_ page: Page, of guide: ChangeGuide) -> (short: String, long: String) {
    switch page {
    case .overview: ("Overview", "Overview")
    case .part(let index):
      ("Part \(index + 1) of \(guide.parts.count)", "\(index + 1). \(guide.parts[index].title)")
    case .smaller: ("Smaller changes", "Smaller changes")
    }
  }

  /// What the button on the page at `index` says; nil on the last one.
  func onward(from index: Int) -> String? {
    guard index + 1 < count else { return nil }
    if pages[index + 1] == .smaller { return "Smaller changes" }
    return index == 0 ? "Start" : "Next part"
  }

  /// The page whose code is read beside `page`: the overview has none and leads to the first part.
  func code(beside page: Page) -> Page { page == .overview && count > 1 ? pages[1] : page }

  /// The files a page is about, a part's in one group without a title.
  func groups(_ page: Page, of guide: ChangeGuide, in list: ChangeList)
    -> [ChangeGuide.Smaller.Group]
  {
    switch page {
    case .overview: []
    case .part(let index): [.init(title: "", files: guide.parts[index].files)]
    case .smaller: guide.smallerGroups(in: list)
    }
  }
}

/// Where the reader is in the guide, and the way to any other part.
struct GuidePageMenu: View {
  let guide: ChangeGuide
  @Binding var page: Int

  var body: some View {
    let pages = GuidePages(guide)
    Menu {
      Picker("Part", selection: $page) {
        ForEach(0..<pages.count, id: \.self) { Text(pages.name(pages[$0], of: guide).long).tag($0) }
      }
    } label: {
      HStack(spacing: NessaSpacing.xxs) {
        Text(pages.name(pages[page], of: guide).short).lineLimit(1)
        NessaIcon(.chevronDown, size: ReviewStyle.markIcon)
      }
      .font(WorkStyle.rowDetail)
      .foregroundStyle(WorkStyle.quietInk)
      .frame(minHeight: WorkStyle.tabHeight)
      .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
  }
}

/// One page of the guide: its words, then the lines they are about. On an opened Duo the words
/// stand on the left and the lines on the right.
struct ChangeGuideView: View {
  enum Showing { case everything, words, code }

  let review: ChangeReview
  let guide: ChangeGuide
  let list: ChangeList
  var showing = Showing.everything
  /// What a file's name leads to: the whole file, or its lines beside the words.
  let open: (ChangeGuide.File) -> Void
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    let pages = GuidePages(guide)
    let page = showing == .code ? pages.code(beside: pages[review.guidePage]) : pages[review.guidePage]
    ScrollViewReader { reader in
      scroll(page, pages.groups(page, of: guide, in: list))
        .onChange(of: review.guideSpot, initial: true) { _, spot in
          guard showing == .code, let spot else { return }
          withAnimation(reduceMotion ? nil : NessaMotion.standard()) {
            reader.scrollTo(spot, anchor: .top)
          }
          review.guideSpot = nil
        }
    }
    .id(page)
    .transition(.opacity)
    .animation(reduceMotion ? nil : NessaMotion.standard(), value: page)
  }

  private func scroll(_ page: GuidePages.Page, _ groups: [ChangeGuide.Smaller.Group]) -> some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 0) {
        if showing != .code { heading(page) }
        ForEach(groups.indices, id: \.self) { index in
          if !groups[index].title.isEmpty {
            Text(groups[index].title)
              .font(WorkStyle.button).foregroundStyle(WorkStyle.ink)
              .padding(.horizontal, WorkStyle.horizontal)
              .padding(.top, NessaSpacing.md)
              .accessibilityAddTraits(.isHeader)
          }
          ForEach(groups[index].files, id: \.self) { file in
            GuideFileSection(
              review: review, file: file, showsCode: showing != .words, open: { open(file) })
          }
        }
      }
      .padding(.vertical, NessaSpacing.xs)
    }
    .messagesScrollEdges()
  }

  @ViewBuilder private func heading(_ page: GuidePages.Page) -> some View {
    if review.guideIsOlder {
      Text("Written before the latest changes")
        .font(WorkStyle.group).foregroundStyle(WorkStyle.faintInk)
        .padding(.horizontal, WorkStyle.horizontal)
        .padding(.bottom, NessaSpacing.xs)
    }
    switch page {
    case .overview:
      words(guide.title, guide.summary)
      points
    case .part(let index):
      words(guide.parts[index].title, guide.parts[index].text)
    case .smaller:
      words("Smaller changes", guide.smaller?.summary ?? "")
    }
  }

  private func words(_ title: String, _ text: String) -> some View {
    VStack(alignment: .leading, spacing: NessaSpacing.xs) {
      Text(title).font(ReviewStyle.guideTitle).accessibilityAddTraits(.isHeader)
      Text(text).font(ReviewStyle.guideText).lineSpacing(ReviewStyle.guideLineSpacing)
        .textSelection(.enabled)
    }
    .foregroundStyle(WorkStyle.ink)
    .fixedSize(horizontal: false, vertical: true)
    .padding(.horizontal, WorkStyle.horizontal)
    .padding(.bottom, NessaSpacing.xs)
  }

  private var points: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.xs) {
      Text("Worth a look").font(WorkStyle.button).foregroundStyle(WorkStyle.ink)
        .accessibilityAddTraits(.isHeader)
      ForEach(guide.points.indices, id: \.self) { index in
        HStack(alignment: .firstTextBaseline, spacing: NessaSpacing.xs) {
          Text(verbatim: "•").accessibilityHidden(true)
          Text(guide.points[index]).fixedSize(horizontal: false, vertical: true)
        }
        .font(WorkStyle.body)
        .foregroundStyle(WorkStyle.quietInk)
      }
    }
    .padding(.horizontal, WorkStyle.horizontal)
    .padding(.top, NessaSpacing.sm)
  }
}

/// One file of a part: its name, and the lines the guide points at where they are not beside it.
private struct GuideFileSection: View {
  let review: ChangeReview
  let file: ChangeGuide.File
  let showsCode: Bool
  let open: () -> Void
  /// Longer than this a file is read on its own screen.
  private static let lines = 60

  var body: some View {
    let changed = review.file(file.path)
    VStack(alignment: .leading, spacing: 0) {
      Button(action: open) {
        HStack(spacing: NessaSpacing.sm) {
          VStack(alignment: .leading, spacing: 0) {
            Text(changed?.name ?? file.path).font(WorkStyle.tabTitle).foregroundStyle(WorkStyle.ink)
            if let folder = changed?.folder, !folder.isEmpty {
              Text(folder).font(MessagesStyle.caption).foregroundStyle(WorkStyle.faintInk)
                .truncationMode(.head)
            }
          }
          .lineLimit(1)
          .frame(maxWidth: .infinity, alignment: .leading)
          if let changed {
            WorkCounts(additions: changed.additions, deletions: changed.deletions)
              .font(WorkStyle.rowDetail).fixedSize()
          }
        }
        .padding(.horizontal, WorkStyle.horizontal)
        .frame(minHeight: ReviewStyle.rowHeight)
        .contentShape(Rectangle())
      }
      .buttonStyle(.nessaPress)
      .disabled(changed == nil)
      if changed == nil {
        word("No longer changed")
      } else if showsCode {
        code
      }
    }
    .padding(.top, NessaSpacing.xs)
    .task(id: changed?.sides) { if showsCode { await review.load(file.path) } }
  }

  @ViewBuilder private var code: some View {
    if let whole = review.code(of: file.path) {
      let (part, cut) = whole.excerpt(file.lines, limit: Self.lines)
      LazyVStack(alignment: .leading, spacing: 0) {
        CodeRows(Binding(get: { part }, set: { review.setCode($0, of: file.path) }))
      }
      if cut {
        Button("Read the rest", action: open)
          .font(WorkStyle.rowTitle).foregroundStyle(WorkStyle.quietInk)
          .frame(maxWidth: .infinity, minHeight: WorkStyle.fieldHeight)
          .buttonStyle(.nessaPress)
      }
    } else {
      switch review.state(of: file.path) {
      case .loading, .code: Color.clear.frame(height: ReviewStyle.rowHeight)
      case .nothing(let reason): word(reason)
      case .failed(let error): word(ChangesCopy.reason(error))
      }
    }
  }

  private func word(_ text: String) -> some View {
    Text(text).font(WorkStyle.rowDetail).foregroundStyle(WorkStyle.faintInk)
      .padding(.horizontal, WorkStyle.horizontal)
      .padding(.bottom, NessaSpacing.xs)
  }
}
