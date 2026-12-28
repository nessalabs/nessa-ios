import NessaDesignSystem
import SwiftUI

/// The working chats, as many as the height holds. `old` once the phone stopped hearing about
/// them, when a running clock would say something it doesn't know.
public struct WorkCardView: View {
  private let card: WorkCard
  private let old: Bool
  public init(_ card: WorkCard, old: Bool) {
    self.card = card
    self.old = old
  }

  public var body: some View {
    ViewThatFits(in: .vertical) {
      ForEach(Array(stride(from: card.rows.count, through: 1, by: -1)), id: \.self) { count in
        rows(count)
      }
    }
    .dynamicTypeSize(...WorkCardStyle.largestText)
  }

  private func rows(_ count: Int) -> some View {
    VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      ForEach(card.rows.prefix(count)) { row in
        if let url = WorkCardLink(gateway: row.gateway, chat: row.chat).url {
          Link(destination: url) { WorkCardRow(row: row, old: old) }
        } else {
          WorkCardRow(row: row, old: old)
        }
      }
      let more = card.more + card.rows.count - count
      if more > 0 {
        Text("\(more) more").font(WorkCardStyle.words).foregroundStyle(WorkStyle.quietInk)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

private struct WorkCardRow: View {
  let row: WorkCard.Row
  let old: Bool

  var body: some View {
    HStack(spacing: NessaSpacing.sm) {
      NessaAgentTile(agent: row.agent, size: WorkCardStyle.tile)
      VStack(alignment: .leading, spacing: 0) {
        Text(row.title).font(WorkCardStyle.title).foregroundStyle(WorkStyle.ink)
        Text(words).font(WorkCardStyle.words)
          .foregroundStyle(row.state == .waiting ? NessaColor.warning : WorkStyle.quietInk)
          .contentTransition(.opacity)
      }
      .lineLimit(1)
      .frame(maxWidth: .infinity, alignment: .leading)
      if row.state == .finished {
        WorkCounts(additions: row.additions, deletions: row.deletions)
      } else if !old {
        WorkCardClock(since: row.since, width: WorkCardStyle.timeWidth)
      }
    }
    .accessibilityElement(children: .combine)
  }
  private var words: String {
    old && row.state == .working ? "Open Nessa to see how it goes" : row.words
  }
}

/// How long a chat has been working.
public struct WorkCardClock: View {
  private let since: Date?
  private let width: CGFloat
  private static let longest: TimeInterval = 24 * 60 * 60
  public init(since: Date?, width: CGFloat) {
    self.since = since
    self.width = width
  }
  public var body: some View {
    if let since {
      Text(timerInterval: since...since.addingTimeInterval(Self.longest), countsDown: false)
        .font(WorkCardStyle.time).foregroundStyle(WorkStyle.quietInk)
        .multilineTextAlignment(.trailing)
        .lineLimit(1).minimumScaleFactor(0.5)
        .frame(maxWidth: width, alignment: .trailing)
    }
  }
}
