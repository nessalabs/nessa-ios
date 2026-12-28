import NessaDesignSystem
import SwiftUI

/// A card of a list: its whole title, and under it one quiet line with what tells it apart, how
/// old it is, and its marks at the end.
struct ListCard<Marks: View>: View {
  let title: String
  /// On one line these give way before the age does.
  let facts: [String]
  let updatedAtMs: Double?
  /// It is open beside the list.
  var chosen = false
  @ViewBuilder let marks: Marks
  @Environment(\.dynamicTypeSize) private var textSize

  var body: some View {
    VStack(alignment: .leading, spacing: TasksStyle.cardGap) {
      Text(title)
        .font(TasksStyle.cardTitle)
        .foregroundStyle(TasksStyle.cardTitleInk)
        .multilineTextAlignment(.leading)
        .lineLimit(textSize.isAccessibilitySize ? 6 : 3)
      HStack(spacing: TasksStyle.trailingGap) {
        quietLine
          .font(TasksStyle.cardFacts)
          .foregroundStyle(TasksStyle.cardFactsInk)
          .frame(maxWidth: .infinity, alignment: .leading)
        marks
      }
      // With marks or without, every card's last line has one height.
      .frame(minHeight: TasksStyle.avatar)
    }
    .padding(.horizontal, TasksStyle.cardHorizontal)
    .padding(.vertical, TasksStyle.cardVertical)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(chosen ? TasksStyle.cardChosenFill : TasksStyle.cardFill, in: shape)
    .contentShape(shape)
    #if os(iOS)
      .contentShape(.contextMenuPreview, shape)
    #endif
  }

  private var shape: RoundedRectangle {
    RoundedRectangle(cornerRadius: TasksStyle.cardRadius, style: .continuous)
  }

  @ViewBuilder private var quietLine: some View {
    let facts = facts.joined(separator: ", ")
    let age = updatedAtMs.map { ", " + RelativeAge.short(sinceMs: $0) } ?? ""
    if textSize.isAccessibilitySize {
      Text(facts + age).lineLimit(3).multilineTextAlignment(.leading)
    } else {
      HStack(spacing: 0) {
        Text(facts).lineLimit(1)
        Text(age).fixedSize()
      }
    }
  }
}

/// A question that waits, in a list beside which it is read and answered: only what it asks, the
/// chat it is in and whose it is.
struct WaitingCard: View {
  let permission: NessaPermission
  let source: DecisionSource
  let agent: String?
  let computerLabel: String?
  let chosen: Bool

  var body: some View {
    let facts = [source.chatName, computerLabel].compactMap(\.self)
    ListCard(
      title: permission.headline, facts: facts, updatedAtMs: source.updatedAtMs, chosen: chosen
    ) {
      if let agent { NessaAgentTile(agent: agent, size: TasksStyle.avatar) }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(([permission.headline] + facts + [source.agentName]).joined(separator: ", "))
    .accessibilityAddTraits(chosen ? .isSelected : [])
  }
}
