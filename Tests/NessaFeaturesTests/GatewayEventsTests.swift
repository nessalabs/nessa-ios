import Foundation
import Testing

@testable import NessaFeatures

@Test func everyListenerOfAnEventIsToldInOrderAndNoOther() async {
  var events = GatewayEvents()
  let (first, one) = AsyncStream<Data>.makeStream()
  let (second, two) = AsyncStream<Data>.makeStream()
  let (other, three) = AsyncStream<Data>.makeStream()
  let leaving = UUID()
  events.listen("a", UUID(), one)
  events.listen("a", leaving, two)
  events.listen("b", UUID(), three)
  #expect(events.tell("a", payload: Data("1".utf8)))
  events.leave("a", leaving)
  #expect(events.tell("a", payload: Data("2".utf8)))
  #expect(!events.tell("c", payload: Data()))
  events.finishAll()
  two.finish()
  #expect(!events.tell("a", payload: Data("3".utf8)))
  #expect(await first.reduce(into: [Data]()) { $0.append($1) } == [Data("1".utf8), Data("2".utf8)])
  #expect(await second.reduce(into: [Data]()) { $0.append($1) } == [Data("1".utf8)])
  #expect(await other.reduce(into: [Data]()) { $0.append($1) }.isEmpty)
}
