import Foundation

/// Compact age of a timestamp for list rows: "now", "5m", "3h", "2d", then "Mar 4".
enum RelativeAge {
  static func short(sinceMs updatedAtMs: Double, now: Date = .now) -> String {
    let elapsed = max(0, now.timeIntervalSince1970 - updatedAtMs / 1000)
    if elapsed < 60 { return "now" }
    if elapsed < 3600 { return "\(Int(elapsed / 60))m" }
    if elapsed < 86_400 { return "\(Int(elapsed / 3600))h" }
    let days = Int(elapsed / 86_400)
    if days < 14 { return "\(days)d" }
    let date = Date(timeIntervalSince1970: updatedAtMs / 1000)
    return date.formatted(.dateTime.month(.abbreviated).day())
  }
}
