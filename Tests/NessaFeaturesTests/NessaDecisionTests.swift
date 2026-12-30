import Foundation
import Testing

@testable import NessaFeatures

@Test func nessaDecisionParsesStructuredOwnerAskPayload() {
  let payload = #"""
  {
    "question": "Use SQLite WAL?",
    "summary": "Improves concurrent read performance.",
    "recommended": 0,
    "reason": "Avoids reader blocking during background writes.",
    "steps": ["Profiled write contention", "Verified iOS file protection compatibility"],
    "choices": [
      {
        "label": "Enable WAL",
        "consequence": "Allows concurrent readers and writers.",
        "undo": "easy",
        "effort": "small",
        "pros": ["No reader stalls"],
        "cons": ["Creates -wal sidecar file"]
      },
      {
        "label": "Keep rollback journal",
        "consequence": "No change to storage mode.",
        "undo": "easy",
        "effort": "small"
      }
    ]
  }
  """#
  let permission = NessaPermission(
    review: "r1",
    executionId: "e1",
    permissionId: "p1",
    title: "Fallback title",
    toolName: "architecture",
    argumentsJson: payload,
    options: [
      .init(id: "wal", label: "Enable WAL", effect: "allow"),
      .init(id: "rollback", label: "Keep rollback journal", effect: "deny"),
    ]
  )

  let decision = NessaDecision.from(permission: permission, fallbackBackground: "## Details")
  #expect(decision.question == "Use SQLite WAL?")
  #expect(decision.summary == "Improves concurrent read performance.")
  #expect(decision.recommendedIndex == 0)
  #expect(decision.recommendedChoice?.label == "Enable WAL")
  #expect(decision.reason == "Avoids reader blocking during background writes.")
  #expect(decision.steps.count == 2)
  #expect(decision.choices.count == 2)
  #expect(decision.choices[0].undo == .easy)
  #expect(decision.choices[0].effort == .small)
  #expect(decision.choices[0].pros == ["No reader stalls"])
  #expect(decision.choices[0].cons == ["Creates -wal sidecar file"])
  #expect(decision.background == "## Details")
}

@Test func nessaDecisionFallsBackCleanlyForPlainShellPermissions() {
  let permission = NessaPermission(
    review: "r2",
    executionId: "e2",
    permissionId: "p2",
    title: "Run tests?",
    toolName: "shell",
    argumentsJson: "pnpm test",
    options: [
      .init(id: "allow", label: "Allow once", effect: "allow"),
      .init(id: "deny", label: "Deny", effect: "deny"),
    ]
  )

  let decision = NessaDecision.from(permission: permission, fallbackBackground: nil)
  #expect(decision.question == "Run tests?")
  #expect(decision.commandOrSpec == "pnpm test")
  // Nobody recommended letting it run.
  #expect(decision.recommendedIndex == nil)
  #expect(decision.choices.count == 2)
}
