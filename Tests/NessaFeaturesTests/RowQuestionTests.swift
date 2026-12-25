import SwiftUI
import Testing

@testable import NessaFeatures

@MainActor
@Suite("A question asked from a row")
struct RowQuestionTests {
  private struct Row: Identifiable, Equatable { let id: String }

  private final class Asking {
    var row: Row?
    var binding: Binding<Row?> { Binding(get: { self.row }, set: { self.row = $0 }) }
  }

  @Test("Only the row being asked about shows the question")
  func onlyItsRowAsks() {
    let asking = Asking()
    let first = RowQuestion.isAsked(about: Row(id: "1"), asking: asking.binding)
    let second = RowQuestion.isAsked(about: Row(id: "2"), asking: asking.binding)
    #expect(!first.wrappedValue && !second.wrappedValue)

    asking.row = Row(id: "2")
    #expect(!first.wrappedValue && second.wrappedValue)
  }

  @Test("Closing a row's question ends it, and leaves another row's alone")
  func closingEndsOnlyItsOwn() {
    let asking = Asking()
    let first = RowQuestion.isAsked(about: Row(id: "1"), asking: asking.binding)
    let second = RowQuestion.isAsked(about: Row(id: "2"), asking: asking.binding)

    asking.row = Row(id: "2")
    first.wrappedValue = false
    #expect(asking.row == Row(id: "2"))

    second.wrappedValue = false
    #expect(asking.row == nil)
  }
}
