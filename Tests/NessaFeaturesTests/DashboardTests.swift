import Foundation
import Testing

@testable import NessaFeatures

private let rows = """
  [{"number":7,"title":"One","state":"open","labels":["bug","ui"],"created":"2026-12-07","closed":null},
  {"number":8,"title":"Two","state":"closed","labels":["bug"],"created":"2026-12-13","closed":"2026-12-15"},
  {"number":9,"title":"Three","state":"closed","labels":[],"created":"2026-12-21","closed":"2026-12-26"}]
  """
private func file(metrics: String, blocks: String = "[]", summary: String = "null") -> Data {
  Data(
    """
    {"format":"nessa.dashboard/1","title":"T","summary":\(summary),
    "sources":[{"id":"s","name":"S","rows":\(rows)}],"metrics":[\(metrics)],"blocks":\(blocks)}
    """.utf8)
}
private func metric(_ id: String, _ formula: String, format: String = "number") -> String {
  #"{"id":"\#(id)","label":"\#(id)","source":"s","formula":\#(formula),"format":"\#(format)"}"#
}
private let all = metric("all", #"{"count":{}}"#)
private let closed = metric("closed", #"{"count":{"where":{"state":"closed"}}}"#)

private func value(_ metrics: String..., of id: String) throws -> DashboardResults.Value? {
  DashboardResults(try Dashboard.read(file(metrics: metrics.joined(separator: ","))))[id]
}

@Test func aDashboardCountsDividesAndMeasuresItsRows() throws {
  #expect(try value(all, of: "all") == .number(3))
  #expect(try value(closed, of: "closed") == .number(2))
  // Listed before what it is worked out from.
  #expect(
    try value(metric("share", #"{"ratio":{"of":"closed","to":"all"}}"#), all, closed, of: "share")
      == .number(2.0 / 3))
  #expect(
    try value(metric("days", #"{"median":{"daysBetween":["created","closed"]}}"#), of: "days")
      == .number(3.5))
  #expect(
    try value(metric("ui", #"{"rows":{"where":{"labels":"ui"}}}"#), of: "ui") == .rows([0]))
  #expect(
    try value(metric("not", #"{"count":{"where":{"state":{"not":"open"}}}}"#), of: "not")
      == .number(2))
  #expect(
    try value(metric("t", #"{"count":{"where":{"title":{"contains":"TWO"}}}}"#), of: "t")
      == .number(1))
}

@Test func aDashboardGroupsByFieldAndFillsEmptyWeeks() throws {
  #expect(
    try value(metric("by", #"{"countBy":{"field":"labels"}}"#), of: "by")
      == .groups([.init(key: "bug", value: 2), .init(key: "ui", value: 1)]))
  #expect(
    try value(metric("top", #"{"countBy":{"field":"labels","top":1}}"#), of: "top")
      == .groups([.init(key: "bug", value: 2)]))
  // Monday to Sunday: the 7th and the 13th are one week, and the week without any is there.
  #expect(
    try value(metric("week", #"{"perWeek":{"field":"created"}}"#), of: "week")
      == .weeks([
        .init(key: "2026-12-07", value: 2), .init(key: "2026-12-14", value: 0),
        .init(key: "2026-12-21", value: 1),
      ]))
}

@Test func aDashboardSaysWhyAMetricCannotBeWorkedOut() throws {
  let a = metric("a", #"{"ratio":{"of":"b","to":"b"}}"#)
  let b = metric("b", #"{"ratio":{"of":"a","to":"a"}}"#)
  guard case .problem = try value(a, b, of: "a") else {
    Issue.record("a circle has no value")
    return
  }
  let none = metric("none", #"{"count":{"where":{"state":"gone"}}}"#)
  #expect(
    try value(all, none, metric("r", #"{"ratio":{"of":"all","to":"none"}}"#), of: "r")
      == .number(nil))
}

@Test(arguments: [
  #"{"format":"nessa.dashboard/2","title":"T","sources":[],"metrics":[],"blocks":[]}"#,
  #"{"format":"nessa.dashboard/1","title":"T","sources":[],"metrics":[],"blocks":[{"kind":"trend","metric":"x"}]}"#,
  #"{"format":"nessa.dashboard/1","title":"T","sources":[],"metrics":[],"blocks":[{"kind":"card"}]}"#,
  "[]",
])
func aFileThatIsNoDashboardIsRefused(_ text: String) {
  #expect(throws: (any Error).self) { try Dashboard.read(Data(text.utf8)) }
}

@Test func aDashboardsBlocksOnlyShowWhatFitsThem() {
  #expect(throws: (any Error).self) {
    try Dashboard.read(file(metrics: all, blocks: #"[{"kind":"table","metric":"all"}]"#))
  }
  #expect(throws: Never.self) {
    try Dashboard.read(file(metrics: all, blocks: #"[{"kind":"stats","items":[{"metric":"all"}]}]"#))
  }
}

@Test func aDashboardsNumbersReadAsOnTheDesktop() throws {
  #expect(Dashboard.Metric.Format.percent.words(2.0 / 3) == "67%")
  #expect(Dashboard.Metric.Format.days.words(1) == "1 day")
  #expect(Dashboard.Metric.Format.days.words(3.5) == "3.5 days")
  #expect(Dashboard.Metric.Format.number.words(12_345.678) == "12,345.7")
  #expect(Dashboard.Metric.Format.number.words(nil) == "–")
  let dashboard = try Dashboard.read(
    file(metrics: all + "," + closed, summary: #""{closed} of {all}, {other} left""#))
  #expect(dashboard.summary(in: DashboardResults(dashboard)) == "2 of 3, {other} left")
}

@Test func aRowIsOneLineByItsNumberAndTitle() throws {
  let dashboard = try Dashboard.read(file(metrics: all))
  let line = DashboardRowLine(dashboard.sources[0].rows[0], at: 0)
  #expect(line.id == "7")
  #expect(line.text == "One")
  #expect(line.tags == ["bug", "ui"])
  #expect(DashboardRowLine(["b": .number(2), "a": .none], at: 4).text == "a: – · b: 2")
  #expect(DashboardRowLine(["b": .number(2)], at: 4).id == "5")
}

@Test func calendarDaysCountAcrossLeapYearsAndRefuseDaysThatAreNone() {
  #expect(CalendarDay("1970-01-01")?.number == 0)
  #expect(CalendarDay("2024-02-29")?.text == "2024-02-29")
  #expect(CalendarDay("2023-02-29") == nil)
  #expect(CalendarDay("2026-13-01") == nil)
  #expect(CalendarDay("2026-12-28T10:00:00Z")?.text == "2026-12-28")
  #expect(CalendarDay("2026-12-27")?.monday.text == "2026-12-21")
  #expect(CalendarDay("2026-12-28")?.monday.text == "2026-12-28")
  #expect(CalendarDay("1969-12-31")?.monday.text == "1969-12-29")
}
