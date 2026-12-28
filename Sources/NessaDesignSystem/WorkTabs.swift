import SwiftUI

/// A few fixed answers side by side, each one tap away. A list that can grow is a menu instead.
public struct WorkTabs<Value: Hashable>: View {
  private let label: String
  private let choices: [(value: Value, title: String)]
  @Binding private var selection: Value
  @Namespace private var lit
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.isEnabled) private var enabled

  public init(
    _ label: String, _ choices: [(value: Value, title: String)], selection: Binding<Value>
  ) {
    self.label = label
    self.choices = choices
    _selection = selection
  }

  public var body: some View {
    HStack(spacing: 0) {
      ForEach(choices, id: \.value) { choice in
        let chosen = choice.value == selection
        Button {
          withAnimation(reduceMotion ? nil : NessaMotion.morph) { selection = choice.value }
        } label: {
          Text(choice.title)
            .font(WorkTabsStyle.title)
            .foregroundStyle(chosen ? WorkStyle.ink : WorkStyle.quietInk)
            .lineLimit(1)
            .padding(.horizontal, WorkTabsStyle.inset)
            .frame(minWidth: WorkTabsStyle.width, minHeight: WorkTabsStyle.height)
            .background {
              if chosen {
                RoundedRectangle(cornerRadius: WorkTabsStyle.litRadius, style: .continuous)
                  .fill(WorkTabsStyle.litFill)
                  .matchedGeometryEffect(id: "lit", in: lit)
              }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.nessaPress)
      }
    }
    .padding(WorkTabsStyle.edge)
    .background(
      WorkStyle.fieldFill,
      in: RoundedRectangle(
        cornerRadius: WorkTabsStyle.litRadius + WorkTabsStyle.edge, style: .continuous)
    )
    .fixedSize()
    .opacity(enabled ? 1 : 0.4)
    .sensoryFeedback(.selection, trigger: selection)
    .accessibilityRepresentation {
      Picker(label, selection: $selection) {
        ForEach(choices, id: \.value) { Text($0.title).tag($0.value) }
      }
      .pickerStyle(.segmented)
    }
  }
}

public enum WorkTabsStyle {
  public static let title = Font.system(.subheadline, weight: .medium)
  public static let width: CGFloat = 56
  public static let height: CGFloat = 38
  public static let inset: CGFloat = 14
  /// Between a tab and the ground it stands on.
  public static let edge: CGFloat = 3
  public static let litRadius: CGFloat = 11
  public static let litFill = Color(hex: 0x3A3A3C)
}
