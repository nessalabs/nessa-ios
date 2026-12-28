#if os(iOS)
  import ActivityKit
  import Foundation
  import NessaWorkCard

  /// The card as a Live Activity. The phone draws it with the app's widget; an app built without
  /// that widget has no card.
  @MainActor final class SystemWorkCard: WorkCardShowing {
    private var activity: Activity<WorkCardAttributes>?
    /// What the phone is told, one after another.
    private var telling: Task<Void, Never>?

    /// A card from before the app was quit says nothing true any more.
    init() {
      let left = Activity<WorkCardAttributes>.activities.map(\.id)
      tell { for id in left { await Self.of(id)?.end(nil, dismissalPolicy: .immediate) } }
    }

    var shown: Bool { activity.map { [.active, .stale].contains($0.activityState) } ?? false }

    func show(_ card: WorkCard, until: Date, ringing: (title: String, words: String)?) {
      let content = ActivityContent(state: card, staleDate: until)
      guard let id = activity?.id else {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        activity = try? Activity.request(attributes: WorkCardAttributes(), content: content)
        return
      }
      let alert = ringing.map {
        AlertConfiguration(
          title: "\($0.title)", body: "\($0.words)", sound: .default)
      }
      tell { await Self.of(id)?.update(content, alertConfiguration: alert) }
    }

    func end(leaving card: WorkCard?) {
      guard let id = activity?.id else { return }
      activity = nil
      let content = card.map { ActivityContent(state: $0, staleDate: nil) }
      tell { await Self.of(id)?.end(content, dismissalPolicy: card == nil ? .immediate : .default) }
    }

    func settled() async { await telling?.value }

    private func tell(_ work: @escaping @Sendable () async -> Void) {
      telling = Task { [telling] in
        await telling?.value
        await work()
      }
    }
    private nonisolated static func of(_ id: String) -> Activity<WorkCardAttributes>? {
      Activity<WorkCardAttributes>.activities.first { $0.id == id }
    }
  }
#endif
