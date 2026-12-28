import ActivityKit
import NessaDesignSystem
import NessaWorkCard
import SwiftUI
import WidgetKit

@main
struct NessaWorkWidgets: WidgetBundle {
  var body: some Widget { NessaWorkWidget() }
}

/// The working chats on the Lock Screen and around the Dynamic Island.
struct NessaWorkWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: WorkCardAttributes.self) { context in
      WorkCardView(context.state, old: context.isStale)
        .padding(NessaSpacing.md)
        .activityBackgroundTint(WorkCardStyle.ground)
        .activitySystemActionForegroundColor(NessaColor.foreground)
    } dynamicIsland: { context in
      let first = context.state.rows.first
      return DynamicIsland {
        DynamicIslandExpandedRegion(.bottom) {
          WorkCardView(context.state, old: context.isStale)
        }
      } compactLeading: {
        NessaAgentTile(agent: first?.agent, size: WorkCardStyle.islandTile)
      } compactTrailing: {
        if first?.state == .waiting {
          NessaIcon(.decisions, size: WorkCardStyle.islandTile)
            .foregroundStyle(NessaColor.warning)
        } else if first?.state == .finished {
          NessaIcon(.check, size: WorkCardStyle.islandTile)
        } else if !context.isStale {
          WorkCardClock(since: first?.since, width: WorkCardStyle.islandTimeWidth)
        }
      } minimal: {
        NessaAgentTile(agent: first?.agent, size: WorkCardStyle.islandTile)
      }
      .widgetURL(first.flatMap { WorkCardLink(gateway: $0.gateway, chat: $0.chat).url })
    }
  }
}
