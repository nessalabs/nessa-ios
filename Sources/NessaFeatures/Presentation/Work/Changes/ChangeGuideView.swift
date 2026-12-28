import NessaDesignSystem
import SwiftUI

/// The guide's pages in reading order: what the change is, its parts, and the smaller changes.
struct GuidePages {
  enum Page: Equatable {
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

/// One page of the guide: its words, then the lines they are about.
struct ChangeGuideView: View {
  let review: ChangeReview
  let guide: ChangeGuide
  let list: ChangeList
  let open: (String) -> Void
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    let page = GuidePages(guide)[review.guidePage]
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 0) {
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
          files(guide.parts[index].files)
        case .smaller:
          words("Smaller changes", guide.smaller?.summary ?? "")
          let groups = guide.smallerGroups(in: list)
          ForEach(groups.indices, id: \.self) { index in
            Text(groups[index].title)
              .font(WorkStyle.button).foregroundStyle(WorkStyle.ink)
              .padding(.horizontal, WorkStyle.horizontal)
              .padding(.top, NessaSpacing.md)
              .accessibilityAddTraits(.isHeader)
            files(groups[index].files)
          }
        }
      }
      .padding(.vertical, NessaSpacing.xs)
    }
    .messagesScrollEdges()
    .id(review.guidePage)
    .transition(.opacity)
    .animation(reduceMotion ? nil : NessaMotion.standard(), value: review.guidePage)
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

  private func files(_ files: [ChangeGuide.File]) -> some View {
    ForEach(files.indices, id: \.self) { index in
      GuideFileSection(review: review, file: files[index], open: { open(files[index].path) })
    }
  }
}

/// One file of a part: its name, which opens it, and the lines the guide points at.
private struct GuideFileSection: View {
  let review: ChangeReview
  let file: ChangeGuide.File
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
      if changed != nil { code } else { word("No longer changed") }
    }
    .padding(.top, NessaSpacing.xs)
    .task(id: changed?.sides) { await review.load(file.path) }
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
