import SwiftUI

/// The pill row's measures: a short capsule per choice, its label and its quiet count.
public enum NessaPillStyle {
  public static let height: CGFloat = 32
  public static let horizontal: CGFloat = 14
  public static let gap: CGFloat = NessaSpacing.xs
  public static let countGap: CGFloat = 6
  public static let label = Font.system(.footnote, weight: .medium)
  public static let count = Font.system(.footnote, weight: .medium)
  /// The chosen pill: lit, with the ground's dark ink on it.
  public static let chosenFill = NessaColor.foreground
  public static let chosenInk = NessaColor.background
  /// Every other pill: glass, with quiet ink.
  public static let ink = NessaColor.mutedForeground
  /// A count sits a little quieter than its label.
  public static let countOpacity: Double = 0.6
}

/// A row of capsule pills choosing one page of a screen (Threads, Tasks, Artifacts): the
/// chosen one filled light with dark ink, the others glass with quiet ink, each with an
/// optional count. Assistive technologies read each pill as a selectable button.
public struct NessaPillTabs<ID: Hashable>: View {
  public struct Item: Identifiable {
    public let id: ID
    public let title: String
    public let count: Int?
    public init(id: ID, title: String, count: Int? = nil) {
      self.id = id
      self.title = title
      self.count = count
    }
  }
  private let items: [Item]
  @Binding private var selection: ID
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  public init(_ items: [Item], selection: Binding<ID>) {
    self.items = items
    _selection = selection
  }

  public var body: some View {
    HStack(spacing: NessaPillStyle.gap) {
      ForEach(items) { item in
        pill(item)
      }
      Spacer(minLength: 0)
    }
    .sensoryFeedback(.selection, trigger: selection)
  }

  private func pill(_ item: Item) -> some View {
    let chosen = item.id == selection
    return Button {
      withAnimation(reduceMotion ? nil : NessaMotion.morph) { selection = item.id }
    } label: {
      HStack(alignment: .firstTextBaseline, spacing: NessaPillStyle.countGap) {
        Text(item.title).font(NessaPillStyle.label)
        if let count = item.count, count > 0 {
          Text(count, format: .number).font(NessaPillStyle.count.monospacedDigit())
            .opacity(NessaPillStyle.countOpacity)
        }
      }
      .lineLimit(1)
      .foregroundStyle(chosen ? NessaPillStyle.chosenInk : NessaPillStyle.ink)
      .padding(.horizontal, NessaPillStyle.horizontal)
      .frame(minHeight: NessaPillStyle.height)
      .modifier(PillSurface(chosen: chosen))
      .contentShape(Capsule())
    }
    .buttonStyle(NessaPressStyle(scale: MessagesStyle.headerPressScale))
    .accessibilityLabel(item.count.map { "\(item.title), \($0)" } ?? item.title)
    .accessibilityAddTraits(chosen ? .isSelected : [])
  }
}

/// The chosen pill's lit fill, or the glass every other pill sits in.
private struct PillSurface: ViewModifier {
  let chosen: Bool
  func body(content: Content) -> some View {
    if chosen {
      content.background(NessaPillStyle.chosenFill, in: Capsule())
    } else {
      content.messagesGlass()
    }
  }
}
