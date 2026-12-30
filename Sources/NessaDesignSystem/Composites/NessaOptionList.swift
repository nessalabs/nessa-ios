import SwiftUI

/// The letter an answer goes by, on its card and in ``NessaAnswerBar``: A, B, C and on.
public enum NessaOptionLetter {
  public static func at(_ index: Int) -> String {
    UnicodeScalar(UInt8(ascii: "A") + UInt8(index % 26)).description
  }
}

/// Selectable answer cards for agent questions, highlighting the chosen option with
/// `NessaColor.optionChosen` and an explicit check mark (never color-only).
public struct NessaOptionList<OptionID: Hashable>: View {
  public struct Option: Identifiable {
    public let id: OptionID
    public let title: String
    public let rationale: String?
    public let isRecommended: Bool
    /// What speaks for and against it, one short line each.
    public let notes: [String]

    public init(
      id: OptionID,
      title: String,
      rationale: String? = nil,
      isRecommended: Bool = false,
      notes: [String] = []
    ) {
      self.id = id
      self.title = title
      self.rationale = rationale
      self.isRecommended = isRecommended
      self.notes = notes
    }
  }

  /// What the answers stand on, which decides their ground and the room between them.
  public enum Place { case card, page }

  @Environment(\.nessaMetrics) private var metrics
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private let options: [Option]
  private let place: Place
  private let isLettered: Bool
  @Binding private var selection: OptionID?

  public init(
    options: [Option],
    on place: Place = .card,
    isLettered: Bool = false,
    selection: Binding<OptionID?>
  ) {
    self.options = options
    self.place = place
    self.isLettered = isLettered
    self._selection = selection
  }

  public var body: some View {
    VStack(spacing: place == .page ? NessaSpacing.sm : NessaSpacing.xs) {
      ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
        let isSelected = selection == option.id
        let shape = RoundedRectangle(cornerRadius: metrics.answerRadius, style: .continuous)

        Button {
          withAnimation(reduceMotion ? nil : NessaMotion.standard()) {
            selection = option.id
          }
        } label: {
          HStack(alignment: .top, spacing: NessaSpacing.sm) {
            if isLettered { NessaLetterTile(NessaOptionLetter.at(index)) }
            VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
              heading(option)

              if let rationale = option.rationale, !rationale.isEmpty {
                Text(rationale)
                  .nessaFont(.secondLine)
                  .foregroundStyle(NessaColor.quietInk)
                  .multilineTextAlignment(.leading)
              }

              if !option.notes.isEmpty {
                VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
                  ForEach(option.notes, id: \.self) { Text($0) }
                }
                .nessaFont(.age)
                .foregroundStyle(NessaColor.quietInk)
                .multilineTextAlignment(.leading)
                .padding(.top, NessaSpacing.xxs)
              }
            }
            // Every line in full, also in a sheet shorter than its answers.
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)

            selectionIndicator(isSelected: isSelected)
              .padding(.top, 2)
          }
          .padding(.horizontal, NessaSpacing.md)
          .padding(.vertical, NessaSpacing.sm)
          .frame(
            maxWidth: .infinity,
            minHeight: max(metrics.answerMinHeight, metrics.minTapTarget),
            alignment: .leading
          )
          .background(isSelected ? NessaColor.optionChosen : ground, in: shape)
          .contentShape(shape)
        }
        .buttonStyle(.nessaPress)
        .id(option.id)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
      }
    }
  }

  /// The title with its mark beside it where both fit on one line, else under it.
  @ViewBuilder
  private func heading(_ option: Option) -> some View {
    let title = Text(option.title)
      .nessaFont(.text)
      .foregroundStyle(NessaColor.ink)
      .multilineTextAlignment(.leading)
    if option.isRecommended {
      let mark = NessaCountLabel("Recommended", style: .pill)
      ViewThatFits(in: .horizontal) {
        HStack(alignment: .firstTextBaseline, spacing: NessaSpacing.xs) {
          title.lineLimit(1)
          mark
        }
        VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
          title
          mark
        }
      }
    } else {
      title
    }
  }

  private var ground: Color { place == .page ? NessaColor.surface : NessaColor.option }

  @ViewBuilder
  private func selectionIndicator(isSelected: Bool) -> some View {
    if isSelected {
      ZStack {
        Circle()
          .fill(NessaColor.ink)
        NessaIcon(.check, size: 11, weight: 2.0)
          .foregroundStyle(NessaColor.ground)
      }
      .frame(width: 20, height: 20)
      .accessibilityHidden(true)
    } else {
      Circle()
        .strokeBorder(NessaColor.hairline, lineWidth: 1.5)
        .frame(width: 20, height: 20)
        .accessibilityHidden(true)
    }
  }
}

// MARK: - Previews

private struct NessaOptionListPreview: View {
  @State private var selection: String? = "keep"

  private let options: [NessaOptionList<String>.Option] = [
    .init(
      id: "keep",
      title: "Keep existing gateway protocol",
      rationale: "Works immediately with current workstations and shows a neutral mark when the agent is unknown.",
      isRecommended: true
    ),
    .init(
      id: "extend",
      title: "Wait for server schema update",
      rationale: "Blocks the mobile refactor until SessionRow adds optional agent and plan progress fields."
    ),
    .init(
      id: "skip",
      title: "Hide progress rings in lists"
    ),
  ]

  var body: some View {
    NessaCard {
      VStack(alignment: .leading, spacing: NessaSpacing.md) {
        Text("How should the list render sessions without agent metadata?")
          .nessaFont(.question)
          .foregroundStyle(NessaColor.ink)

        NessaOptionList(options: options, selection: $selection)
      }
    }
    .padding(NessaSpacing.md)
    .background(NessaColor.ground)
  }
}

#Preview("OptionList — Dark") {
  NessaOptionListPreview()
    .preferredColorScheme(.dark)
}

#Preview("OptionList — Light") {
  NessaOptionListPreview()
    .preferredColorScheme(.light)
}

#Preview("OptionList — Duo") {
  NessaOptionListPreview()
    .environment(\.nessaMetrics, .duo)
    .preferredColorScheme(.dark)
}

#Preview("OptionList — Accessibility XXL") {
  NessaOptionListPreview()
    .environment(\.dynamicTypeSize, .accessibility3)
    .preferredColorScheme(.dark)
}
