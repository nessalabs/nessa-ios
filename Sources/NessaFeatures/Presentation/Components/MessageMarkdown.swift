import NessaDesignSystem
import SwiftUI

/// An agent reply drawn as markdown blocks: headings, lists, task lists, code, quotes, rules
/// and tables, each keeping its inline styles.
struct MessageMarkdown: View {
  let blocks: [MarkdownBlock]
  let editorial: Bool

  init(_ text: String, editorial: Bool = false) {
    blocks = MarkdownBlocks.parse(text)
    self.editorial = editorial
  }

  var body: some View {
    VStack(
      alignment: .leading,
      spacing: editorial ? NessaDocumentStyle.blockSpacing : MessagesStyle.markdownBlockSpacing
    ) {
      ForEach(Array(blocks.enumerated()), id: \.element.id) { index, block in
        MarkdownBlockView(block: block, editorial: editorial, isFirst: index == 0)
      }
    }
  }
}

/// One markdown block, shared by chat replies, decision documents and the text file viewer.
struct MarkdownBlockView: View {
  let block: MarkdownBlock
  let editorial: Bool
  let isFirst: Bool
  /// A whole markdown file: headings step down in size by level, as in a document.
  var levelledHeadings = false

  var body: some View {
    // A long page measured in one go otherwise gives a paragraph a line too few.
    content.fixedSize(horizontal: false, vertical: true)
  }

  @ViewBuilder private var content: some View {
    switch block.kind {
    case .heading(let level):
      ChatText(block.text)
        .font(headingFont(level))
        .foregroundStyle(MessagesStyle.foreground)
        .padding(.top, editorial && !isFirst ? NessaDocumentStyle.headingTopSpacing : 0)
    case .paragraph:
      ChatText(block.text)
        .foregroundStyle(editorial ? NessaDocumentStyle.bodyInk : MessagesStyle.foreground)
        .lineSpacing(editorial ? NessaDocumentStyle.lineSpacing : 0)
    case .listItem(let ordinal, let depth):
      HStack(alignment: .firstTextBaseline, spacing: MessagesStyle.markdownMarkerGap) {
        Text(ordinal.map { "\($0)." } ?? (depth > 1 ? "◦" : "•"))
          .monospacedDigit()
          .foregroundStyle(MessagesStyle.secondary)
        ChatText(block.text)
          .foregroundStyle(editorial ? NessaDocumentStyle.bodyInk : MessagesStyle.foreground)
          .lineSpacing(editorial ? NessaDocumentStyle.lineSpacing : 0)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      .padding(.leading, CGFloat(depth - 1) * MessagesStyle.markdownListIndent)
    case .task(let done, let depth):
      HStack(alignment: .firstTextBaseline, spacing: MessagesStyle.markdownMarkerGap) {
        // In a document a finished item is checked in the accent and struck through.
        Image(systemName: done ? (editorial ? "checkmark.square.fill" : "checkmark.square") : "square")
          .font(MessagesStyle.markdownTaskBox)
          .foregroundStyle(
            done && editorial ? NessaDocumentStyle.taskDoneInk : MessagesStyle.secondary)
        ChatText(block.text)
          .strikethrough(done && editorial, color: MessagesStyle.secondary)
          .foregroundStyle(done ? MessagesStyle.secondary : MessagesStyle.foreground)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      .padding(.leading, CGFloat(depth - 1) * MessagesStyle.markdownListIndent)
      .accessibilityElement(children: .combine)
      .accessibilityValue(Text(done ? "done" : "not done"))
    case .code:
      MessageSideScroll {
        Text(block.text).font(MessagesStyle.markdownCode).fixedSize()
          .padding(MessagesStyle.markdownCodeInset)
      }
      .background(
        MessagesStyle.markdownCodeFill,
        in: RoundedRectangle(cornerRadius: MessagesStyle.markdownCodeRadius))
    case .quote:
      HStack(spacing: MessagesStyle.markdownMarkerGap) {
        Capsule().fill(MessagesStyle.secondary).frame(width: MessagesStyle.markdownQuoteBar)
        ChatText(block.text).foregroundStyle(MessagesStyle.secondary)
      }
      .fixedSize(horizontal: false, vertical: true)
    case .rule:
      Rectangle().fill(MessagesStyle.separator).frame(height: MessagesStyle.markdownRule)
    case .table(let columns, let header):
      MarkdownTable(rows: block.rows, columns: columns, header: header)
        .modifier(TableReading(label: block.text, leads: block.rows.joined().contains(where: ChatWords.leads)))
    }
  }

  private func headingFont(_ level: Int) -> Font {
    if levelledHeadings { return TextFileStyle.heading(level) }
    return editorial ? NessaDocumentStyle.heading : MessagesStyle.markdownHeading(level)
  }
}

/// A table is read out as one text, except where something in it can be opened: then cell by
/// cell, as shown.
private struct TableReading: ViewModifier {
  let label: AttributedString
  let leads: Bool

  func body(content: Content) -> some View {
    if leads {
      content.accessibilityElement(children: .contain)
    } else {
      content.accessibilityElement(children: .ignore).accessibilityLabel(Text(label))
    }
  }
}

/// A markdown table as a grid: columns line up, the header row is set apart by a rule,
/// long cells wrap at a readable width, and a wide table scrolls sideways as one.
private struct MarkdownTable: View {
  let rows: [[AttributedString]]
  let columns: [MarkdownBlock.ColumnAlignment]
  let header: Bool

  var body: some View {
    MessageSideScroll {
      Grid(
        alignment: .topLeading, horizontalSpacing: MessagesStyle.markdownTableColumnGap,
        verticalSpacing: MessagesStyle.markdownTableRowGap
      ) {
        ForEach(rows.indices, id: \.self) { row in
          GridRow {
            ForEach(rows[row].indices, id: \.self) { column in
              ChatText(rows[row][column])
                .font(MessagesStyle.markdownTableText)
                .fontWeight(header && row == 0 ? .semibold : .regular)
                .multilineTextAlignment(textAlignment(column))
                .frame(maxWidth: MessagesStyle.markdownTableCellWidth, alignment: alignment(column))
                .fixedSize(horizontal: false, vertical: true)
                .gridColumnAlignment(horizontal(column))
            }
          }
          if row < rows.count - 1 {
            Rectangle()
              .fill(MessagesStyle.separator)
              .frame(height: MessagesStyle.markdownRule)
              .gridCellUnsizedAxes(.horizontal)
          }
        }
      }
      .padding(MessagesStyle.markdownCodeInset)
    }
    .background(
      MessagesStyle.markdownCodeFill,
      in: RoundedRectangle(cornerRadius: MessagesStyle.markdownCodeRadius))
  }

  private func at(_ column: Int) -> MarkdownBlock.ColumnAlignment {
    column < columns.count ? columns[column] : .leading
  }
  private func horizontal(_ column: Int) -> HorizontalAlignment {
    switch at(column) {
    case .leading: return .leading
    case .center: return .center
    case .trailing: return .trailing
    }
  }
  private func alignment(_ column: Int) -> Alignment {
    switch at(column) {
    case .leading: return .leading
    case .center: return .center
    case .trailing: return .trailing
    }
  }
  private func textAlignment(_ column: Int) -> TextAlignment {
    switch at(column) {
    case .leading: return .leading
    case .center: return .center
    case .trailing: return .trailing
    }
  }
}

/// Content wider than the bubble (code, a table) that scrolls sideways. In the held message's
/// preview, a still image that can't hold a scroll view, it shows its leading part clipped to the
/// bubble instead of a blank.
struct MessageSideScroll<Content: View>: View {
  @ViewBuilder let content: Content
  @Environment(\.messageSnapshot) private var snapshot

  var body: some View {
    if snapshot {
      content.frame(minWidth: 0, maxWidth: .infinity, alignment: .leading).clipped()
    } else {
      ScrollView(.horizontal, showsIndicators: false) { content }
    }
  }
}
