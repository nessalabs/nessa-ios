import SwiftUI
import Testing

@testable import NessaDesignSystem

private struct Row: Identifiable, Equatable {
  let id: String
}

private func merged(_ items: String, into drawn: String) -> String {
  func rows(_ text: String) -> [Row] { text.map { Row(id: String($0)) } }
  return NessaFoldingRows<Row, EmptyView>.merged(rows(items), into: rows(drawn))
    .map(\.id).joined()
}

@Test func aRowThatLeftFoldsWhereItStood() {
  #expect(merged("", into: "a") == "a")
  #expect(merged("bc", into: "abc") == "abc")
  #expect(merged("ac", into: "abc") == "abc")
  #expect(merged("a", into: "abc") == "abc")
  // One came in as another left.
  #expect(merged("ad", into: "ab") == "abd")
  #expect(merged("ab", into: "ab") == "ab")
}
