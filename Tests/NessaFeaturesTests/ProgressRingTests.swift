import SwiftUI
import Testing

@testable import NessaDesignSystem

@Test func aWorkingRingTurnsAtOnePace() {
  let turn = NessaProgressRing.turnSeconds
  let start = Date(timeIntervalSinceReferenceDate: turn * 1000)
  let quarters = (0..<8).map {
    NessaProgressRing.turn(at: start.addingTimeInterval(turn / 4 * Double($0) + turn / 8)).degrees
  }
  for (index, degrees) in quarters.enumerated() {
    #expect(abs(degrees - (45 + 90 * Double(index % 4))) < 0.01)
  }
}
