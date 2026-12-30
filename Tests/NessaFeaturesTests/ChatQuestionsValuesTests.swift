import Foundation
import Testing

@testable import NessaFeatures

@Test func toolCallGroupFormatsConciseOneLineSummary() {
  let empty = ChatToolGroupValue(id: "empty", calls: [])
  #expect(empty.summaryText == "No tool calls")

  let readsAndChecks = ChatToolGroupValue(
    id: "g1",
    calls: [
      .init(id: "1", kind: .read, title: "Read Colors.swift"),
      .init(id: "2", kind: .read, title: "Read Metrics.swift"),
      .init(id: "3", kind: .read, title: "Read Spacing.swift"),
      .init(id: "4", kind: .read, title: "Read Radii.swift"),
      .init(id: "5", kind: .read, title: "Read Type.swift"),
      .init(id: "6", kind: .check, title: "Run verify_architecture.sh"),
      .init(id: "7", kind: .check, title: "Run verify_design_system.sh"),
    ]
  )
  #expect(readsAndChecks.summaryText == "Read 5 files, ran 2 checks")

  let singleEditAndCommand = ChatToolGroupValue(
    id: "g2",
    calls: [
      .init(id: "1", kind: .edit, title: "Edit NessaCard.swift"),
      .init(id: "2", kind: .command, title: "git status"),
    ]
  )
  #expect(singleEditAndCommand.summaryText == "Edited 1 file, ran 1 command")
}

@Test func questionSubmissionStateGatesSendingUntilExplicitSelection() {
  let choices: [QuestionChoiceValue] = [
    .init(id: "a", title: "Keep legacy screens", isRecommended: true),
    .init(id: "b", title: "Delete legacy screens"),
  ]

  var state = QuestionSubmissionState()
  #expect(!state.canSend)
  #expect(state.pendingChoice(in: choices) == nil)

  state.select("a")
  #expect(state.canSend)
  #expect(state.pendingChoice(in: choices)?.id == "a")

  state.isSending = true
  #expect(!state.canSend)
  #expect(state.pendingChoice(in: choices) == nil)

  // Selection cannot be mutated while a submission is in flight.
  state.select("b")
  #expect(state.selectedChoiceID == "a")
}

@Test func changesValuesComputesReviewedCountsAndLineTotals() {
  let empty = ChangesScreenValues(files: [])
  #expect(empty.reviewedCount == 0)
  #expect(empty.totalAdditions == 0)
  #expect(empty.totalDeletions == 0)
  #expect(empty.progressSummary == "0 of 0 reviewed")

  let partial = ChangesScreenValues(
    files: [
      .init(path: "Sources/A.swift", additions: 40, deletions: 5, isReviewed: true),
      .init(path: "Sources/B.swift", additions: 12, deletions: 8, isReviewed: false),
      .init(path: "Sources/C.swift", additions: 3, deletions: 0, isReviewed: true),
    ]
  )
  #expect(partial.reviewedCount == 2)
  #expect(partial.totalAdditions == 55)
  #expect(partial.totalDeletions == 13)
  #expect(partial.progressSummary == "2 of 3 reviewed")
}

@Test func newChatValuesBuildsOrderedPropertyItems() {
  let values = NewChatScreenValues(
    selectedProject: "nessa-ios",
    selectedAgent: "Claude",
    selectedComputer: "MacBook Pro",
    selectedBranch: "ios-v2-ui",
    projects: [.init(id: "nessa-ios", label: "nessa-ios")],
    agents: [.init(id: "claude", label: "Claude")],
    computers: [.init(id: "mbp", label: "MacBook Pro"), .init(id: "studio", label: "Mac Studio")],
    branches: [.init(id: "ios-v2-ui", label: "ios-v2-ui")]
  )

  #expect(values.propertyItems.map(\.id) == ["project", "agent", "computer", "branch"])
  #expect(values.propertyItems.map(\.value) == ["nessa-ios", "Claude", "MacBook Pro", "ios-v2-ui"])
  #expect(values.propertyItems.allSatisfy(\.showsChevron))
}
