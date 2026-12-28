import SwiftUI

/// Nessa's segmented selection: a quiet track with a lit pill that springs to the choice.
/// Assistive technologies see it as a standard segmented picker. Segments in `marked` carry a
/// check before their label, for a tab strip whose tabs are done one by one (a form's answered
/// questions).
public struct MessagesSegmentedControl: View {
  public let labels: [String]
  public let accessibilityLabel: String
  public let marked: Set<Int>
  /// Each label keeps to one line, with a little room at its sides.
  public let oneLineLabels: Bool
  @Binding public var selectedIndex: Int
  @Namespace private var pill
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  public init(
    labels: [String], selectedIndex: Binding<Int>, accessibilityLabel: String = "Selection",
    marked: Set<Int> = [], oneLineLabels: Bool = false
  ) {
    self.labels = labels
    self.accessibilityLabel = accessibilityLabel
    self.marked = marked
    self.oneLineLabels = oneLineLabels
    self._selectedIndex = selectedIndex
  }
  public var body: some View {
    HStack(spacing: 0) {
      ForEach(labels.indices, id: \.self) { index in
        let selected = index == selectedIndex
        Button {
          withAnimation(reduceMotion ? nil : NessaMotion.morph) { selectedIndex = index }
        } label: {
          label(at: index)
            .foregroundStyle(selected ? NessaColor.foreground : NessaColor.mutedForeground)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
              if selected {
                Capsule().fill(NessaColor.muted)
                  .overlay(Capsule().strokeBorder(NessaColor.hairline, lineWidth: 0.5))
                  .matchedGeometryEffect(id: "pill", in: pill)
              }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(NessaPressStyle(scale: 0.97))
      }
    }
    .padding(AgentDetailsStyle.tabInset)
    .frame(minHeight: AgentDetailsStyle.tabHeight)
    .background(NessaColor.card, in: Capsule())
    .overlay(Capsule().strokeBorder(NessaColor.hairline, lineWidth: 0.5))
    .sensoryFeedback(.selection, trigger: selectedIndex)
    .accessibilityRepresentation {
      Picker(accessibilityLabel, selection: $selectedIndex) {
        ForEach(labels.indices, id: \.self) { index in
          Text(marked.contains(index) ? "\(labels[index]), answered" : labels[index]).tag(index)
        }
      }.pickerStyle(.segmented)
    }
  }

  /// The plain label, unless the segment is marked or asked to keep to one line with room at
  /// its sides (a strip of many short tabs).
  @ViewBuilder private func label(at index: Int) -> some View {
    if oneLineLabels || marked.contains(index) {
      HStack(spacing: NessaSpacing.xxs) {
        if marked.contains(index) {
          Image(systemName: "checkmark").font(MessagesStyle.smallIcon)
        }
        Text(labels[index]).font(AgentDetailsStyle.tabLabel).lineLimit(oneLineLabels ? 1 : nil)
      }
      .padding(.horizontal, oneLineLabels ? NessaSpacing.xs : 0)
    } else {
      Text(labels[index]).font(AgentDetailsStyle.tabLabel)
    }
  }
}
