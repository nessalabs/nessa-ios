import NessaDesignSystem
import Testing

@Test func aSwipeLeadsToThePageBesideAndStopsAtBothEnds() {
  #expect(NessaPageSwipeStyle.neighbor(of: 0, in: 3, travel: -10) == 1)
  #expect(NessaPageSwipeStyle.neighbor(of: 2, in: 3, travel: 10) == 1)
  #expect(NessaPageSwipeStyle.neighbor(of: 0, in: 3, travel: 10) == nil)
  #expect(NessaPageSwipeStyle.neighbor(of: 2, in: 3, travel: -10) == nil)
  #expect(NessaPageSwipeStyle.neighbor(of: 1, in: 3, travel: 0) == nil)
}

@Test func aLongDragOrAFlickTurnsThePageAndOneOnItsWayBackDoesNot() {
  for side in [1.0, -1.0] {
    #expect(NessaPageSwipeStyle.turns(travel: 80 * side, velocity: 0))
    #expect(NessaPageSwipeStyle.turns(travel: 30 * side, velocity: 600 * side))
    #expect(!NessaPageSwipeStyle.turns(travel: 30 * side, velocity: 0))
    #expect(!NessaPageSwipeStyle.turns(travel: 5 * side, velocity: 900 * side))
    #expect(!NessaPageSwipeStyle.turns(travel: 80 * side, velocity: -600 * side))
  }
}
