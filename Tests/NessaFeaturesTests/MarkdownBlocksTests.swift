import Foundation
import Testing

@testable import NessaFeatures

private func kinds(_ markdown: String) -> [MarkdownBlock.Kind] {
  MarkdownBlocks.parse(markdown).map(\.kind)
}

private func texts(_ markdown: String) -> [String] {
  MarkdownBlocks.parse(markdown).map { String($0.text.characters) }
}

@Test func headingsKeepTheirLevelAndText() {
  let markdown = "# One\n\n## Two\n\n### Useful AI projects\n\n###### Six"
  #expect(kinds(markdown) == [
    .heading(level: 1), .heading(level: 2), .heading(level: 3), .heading(level: 6),
  ])
  #expect(texts(markdown) == ["One", "Two", "Useful AI projects", "Six"])
}

@Test func unorderedListsNestAndOrderedListsCount() {
  let markdown = """
    - first
    - second
      - inner
    1. one
    2. two
    """
  #expect(kinds(markdown) == [
    .listItem(ordinal: nil, depth: 1), .listItem(ordinal: nil, depth: 1),
    .listItem(ordinal: nil, depth: 2), .listItem(ordinal: 1, depth: 1),
    .listItem(ordinal: 2, depth: 1),
  ])
  #expect(texts(markdown) == ["first", "second", "inner", "one", "two"])
}

@Test func anOrderedListInsideABulletKeepsItsNumbers() {
  let markdown = "- outer\n  1. a\n  2. b"
  #expect(kinds(markdown) == [
    .listItem(ordinal: nil, depth: 1), .listItem(ordinal: 1, depth: 2),
    .listItem(ordinal: 2, depth: 2),
  ])
}

@Test func aFencedCodeBlockKeepsItsLanguageAndLinesWithoutTheTrailingNewline() {
  let markdown = "Run:\n\n```swift\nlet a = 1\nprint(a)\n```"
  #expect(kinds(markdown) == [.paragraph, .code(language: "swift")])
  #expect(texts(markdown) == ["Run:", "let a = 1\nprint(a)"])
}

@Test func aQuoteAndARuleAreTheirOwnBlocks() {
  let markdown = "> quoted words\n\n---\n\nafter"
  #expect(kinds(markdown) == [.quote, .rule, .paragraph])
  #expect(texts(markdown).first == "quoted words")
}

@Test func inlineStylesStayInsideTheirBlock() throws {
  let blocks = MarkdownBlocks.parse("- **bold** and *it* and `code` and [link](https://nessa.app)")
  #expect(blocks.count == 1)
  let text = try #require(blocks.first?.text)
  #expect(String(text.characters) == "bold and it and code and link")
  let intents = text.runs.compactMap(\.inlinePresentationIntent)
  #expect(intents.contains(.stronglyEmphasized))
  #expect(intents.contains(.emphasized))
  #expect(intents.contains(.code))
  #expect(text.runs.contains { $0.link == URL(string: "https://nessa.app") })
  #expect(text.runs.allSatisfy { $0.presentationIntent == nil })
}

private func cells(_ block: MarkdownBlock) -> [[String]] {
  block.rows.map { $0.map { String($0.characters) } }
}

@Test func aTableBecomesOneGridWithItsHeaderAndAlignedColumns() throws {
  let markdown = """
    Before

    | Name | Count | Note |
    |:-----|------:|:----:|
    | **alpha** | 1 | ok |
    | beta | 22 | |

    After
    """
  let blocks = MarkdownBlocks.parse(markdown)
  #expect(blocks.map(\.kind) == [
    .paragraph, .table(columns: [.leading, .trailing, .center], header: true), .paragraph,
  ])
  let table = blocks[1]
  #expect(cells(table) == [["Name", "Count", "Note"], ["alpha", "1", "ok"], ["beta", "22", ""]])
  #expect(table.rows[1][0].runs.contains { $0.inlinePresentationIntent == .stronglyEmphasized })
  #expect(table.rows.joined().allSatisfy { $0.runs.allSatisfy { $0.presentationIntent == nil } })
  #expect(String(table.text.characters) == "Name\tCount\tNote\nalpha\t1\tok\nbeta\t22\t")
}

@Test func twoTablesStayApart() {
  let markdown = "| a |\n|---|\n| 1 |\n\n| b |\n|---|\n| 2 |"
  let blocks = MarkdownBlocks.parse(markdown)
  #expect(blocks.count == 2)
  #expect(blocks.map(cells) == [[["a"], ["1"]], [["b"], ["2"]]])
}

@Test func taskItemsShowTheirBoxAndKeepTheirText() {
  let markdown = "- [ ] open\n- [x] done\n- plain"
  #expect(kinds(markdown) == [
    .task(done: false, depth: 1), .task(done: true, depth: 1), .listItem(ordinal: nil, depth: 1),
  ])
  #expect(texts(markdown) == ["open", "done", "plain"])
}

@Test func plainAndMalformedTextStillReads() {
  #expect(texts("just words") == ["just words"])
  #expect(kinds("**never closed and `open") == [.paragraph])
  #expect(texts("**never closed and `open").first?.contains("never closed") == true)
  #expect(MarkdownBlocks.parse("").isEmpty)
}

// MARK: - Reading in sections

private let sectioned: [String] = [
  "Hello there.\n\nSecond paragraph.\n\n- a\n- b\n\nAfter the list.\n\n1. one\n2. two\n\nDone.",
  "Before\n\n```swift\nlet a = 1\n\nPlain words in code\n```\n\nAfter",
  "Before\n\n- item\n\n  ```\n  code\n\nWords after an open fence\n\n```\nreal\n\nInside\n```\n\nEnd",
  "See [docs][d].\n\nMore words.\n\n[d]: https://example.com",
  "<div>\n\nWords\n\n</div>\n\nEnd",
  "| a | b |\n|---|---|\n| 1 | 2 |\n\nWords\n\n> quote\n\nAfter quote",
  "~~~\n```\n\nStill code\n\n~~~\n\nOut\n\n    indented\n\nLast",
  "Title\n===\n\nText\r\n\r\nWindows lines\r\n\r\nEnd",
  "\n\nStarts blank\n\n\n\nTwo gaps",
  "See [docs][d].\n\nMore words.\n\n<!-- note -->\n\n[d]: https://example.com",
  "See [docs][d].\n\nMore words.\n\n- list\n  ```\n  code\n  ```\n\n[d]: https://example.com",
  "See [docs][d].\n\nMore words.\n\n> [d]: https://example.com",
]

@Test func readingInSectionsGivesTheSameBlocksAsReadingWhole() {
  for markdown in sectioned {
    #expect(MarkdownBlocks.parse(markdown) == MarkdownBlocks.read(markdown), "\(markdown)")
    #expect(MarkdownSections.split(markdown).joined() == markdown)
  }
}

@Test func everyStepOfAStreamedReplyReadsAsItWouldWhole() {
  for markdown in sectioned {
    for end in markdown.indices {
      let part = String(markdown[..<end])
      #expect(MarkdownBlocks.parse(part) == MarkdownBlocks.read(part), "\(part)")
    }
  }
}

@Test func aGrowingReplyKeepsItsEarlierSections() {
  let start = "First paragraph.\n\nSecond paragraph.\n\nThird"
  let grown = start + " one goes on."
  #expect(
    MarkdownSections.split(start).dropLast() == MarkdownSections.split(grown).dropLast())
  #expect(MarkdownSections.split(grown).count == 3)
}
