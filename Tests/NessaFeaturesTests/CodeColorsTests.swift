import Testing

@testable import NessaFeatures

private func inks(_ text: String, _ path: String) async -> [[CodePiece]] {
  let code = await CodeDocument.file(text, path: path)
  return code.lines.map { code.pieces(of: $0) }
}
private func texts(_ pieces: [[CodePiece]], _ ink: CodeInk) -> [String] {
  pieces.flatMap { $0 }.filter { $0.ink == ink }.map(\.text)
}

@Test func wordsStringsNumbersCallsAndCommentsAreToldApart() async {
  let line = "export const width = fit(\"wide\", 4.5) // the most"
  let pieces = await inks(line, "src/panes.TSX")
  #expect(texts(pieces, .keyword) == ["export", "const"])
  #expect(texts(pieces, .call) == ["fit"])
  #expect(texts(pieces, .string) == ["\"wide\""])
  #expect(texts(pieces, .number) == ["4.5"])
  #expect(texts(pieces, .comment) == ["// the most"])
}

@Test func piecesJoinedAreTheLine() async {
  let text = """
    let größe = "héllo 👋🏽" + 'ü'; `a ${b}
    still` /* one
    two */ x.y(1..2) \\ "never closed
    'a: &'static str = '\\n' é"
    """
  for path in ["a.ts", "a.rs", "a.swift", "a.py", "a.sh", "a.sql", "a.html", "a.css", "a.txt", "a"] {
    let pieces = await inks(text, path)
    #expect(pieces.map { $0.map(\.text).joined() } == CodeLine.file(text).map(\.text), "\(path)")
  }
}

@Test func commentsAndStringsRunOverLines() async {
  let pieces = await inks("a /* one\n\ntwo */ let b = `x\ny` + c", "a.ts")
  #expect(texts(pieces, .comment) == ["/* one", "two */"])
  #expect(texts(pieces, .string) == ["`x", "y`"])
  #expect(texts(pieces, .keyword) == ["let"])
}

@Test func aRustLifetimeIsNotAString() async {
  let pieces = await inks("fn f<'a>(x: &'a str) -> char { 'x' }", "a.rs")
  #expect(texts(pieces, .string) == ["'x'"])
}

@Test func eachSideOfAChangeKeepsItsOwnColors() async {
  let code = await CodeDocument.change(
    old: "/*\nlet a\n*/\nlet b", new: "let a\nlet b", path: "a.swift")
  let removed = code.lines.filter { $0.kind == .removed }.map { code.pieces(of: $0).map(\.ink) }
  #expect(removed.allSatisfy { $0 == [.comment] })
  let new = code.lines.filter { $0.new != nil }.map { code.pieces(of: $0).first?.ink }
  #expect(new == [.keyword, .keyword])
}

@Test func aVeryLongLineIsCutAndTabsAreNarrow() async {
  let pieces = await inks("\t" + String(repeating: "a ", count: 5_000), "a.js")
  let shown = pieces[0].map(\.text).joined()
  #expect(shown.count < 2_010)
  #expect(shown.hasPrefix("  a"))
  #expect(shown.hasSuffix("…"))
}
