import Testing

@testable import NessaFeatures

@Test func theFilterMenuListsEveryStageWithCountsAndChecksTheChosenOne() {
  let counts: [NessaTaskTab: Int] = [.active: 5, .backlog: 0, .done: 1, .all: 6]
  let choices = TaskTabChoice.choices(counts: counts, selected: .done)
  #expect(choices.map(\.tab) == [.active, .backlog, .done, .all])
  #expect(choices.map(\.count) == [5, 0, 1, 6])
  #expect(choices.filter(\.chosen).map(\.tab) == [.done])
  #expect(choices.map(\.title) == ["Active · 5", "Backlog · 0", "Done · 1", "All · 6"])
  // A stage missing from the counts reads as none.
  #expect(TaskTabChoice.choices(counts: [:], selected: .active).map(\.count) == [0, 0, 0, 0])
}

@Test func theFilterButtonReadsAsOnAwayFromActiveOrWithAnotherFilter() {
  #expect(!TaskTabChoice.filtering(tab: .active, otherFilters: false))
  #expect(TaskTabChoice.filtering(tab: .active, otherFilters: true))
  #expect(TaskTabChoice.filtering(tab: .backlog, otherFilters: false))
  #expect(TaskTabChoice.filtering(tab: .all, otherFilters: false))
}
