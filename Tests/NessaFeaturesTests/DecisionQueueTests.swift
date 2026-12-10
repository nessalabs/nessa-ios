import Foundation
import Testing

@testable import NessaFeatures

@Test func relativeAgeBuckets() {
  let now = Date(timeIntervalSince1970: 1_000_000)
  let ms = { (secondsAgo: Double) in (now.timeIntervalSince1970 - secondsAgo) * 1000 }
  #expect(RelativeAge.short(sinceMs: ms(5), now: now) == "now")
  #expect(RelativeAge.short(sinceMs: ms(5 * 60), now: now) == "5m")
  #expect(RelativeAge.short(sinceMs: ms(3 * 3600), now: now) == "3h")
  #expect(RelativeAge.short(sinceMs: ms(2 * 86_400), now: now) == "2d")
  #expect(RelativeAge.short(sinceMs: ms(-60), now: now) == "now")
}

@Test @MainActor func decidingMovesToTheFollowingDecision() {
  #expect(DecisionPager.next(after: "b", in: ["a", "b", "c"]) == "c")
  #expect(DecisionPager.next(after: "c", in: ["a", "b", "c"]) == "a")
  #expect(DecisionPager.next(after: "a", in: ["a"]) == nil)
  #expect(DecisionPager.next(after: "x", in: ["a", "b"]) == "a")
}

@Test @MainActor func categoryLabelsReadAsKinds() {
  #expect(DecisionCategoryPill.label(for: "shell") == "Command")
  #expect(DecisionCategoryPill.label(for: "Migration") == "Migration")
  #expect(DecisionCategoryPill.label(for: "deploy") == "Deploy")
}
