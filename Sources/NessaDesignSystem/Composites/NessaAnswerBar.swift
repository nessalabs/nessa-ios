import SwiftUI

/// What an answer bar stands on: over a page it floats on glass, on a card it is part of it.
public enum NessaAnswerBarPlace: Sendable { case page, card }

/// The bar under a question: one button that goes with the answer picked, and a letter for
/// each answer. A letter only picks. What was sent off can be taken back while it is `held`.
///
/// The bar names an answer by its letter alone, however long its title: ``NessaOptionList`` says
/// each in full beside the same letter.
public struct NessaAnswerBar<ID: Hashable>: View {
  public struct Answer: Identifiable {
    public let id: ID
    public let title: String

    public init(id: ID, title: String) {
      self.id = id
      self.title = title
    }
  }

  public enum Phase: Equatable {
    case choosing
    /// About to be sent.
    case held(ID)
    case sending
  }

  private let answers: [Answer]
  private let picked: ID?
  private let phase: Phase
  private let place: NessaAnswerBarPlace
  private let onPick: (ID) -> Void
  private let onGo: () -> Void
  private let onUndo: () -> Void
  @Environment(\.nessaMetrics) private var metrics
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// - Parameters:
  ///   - picked: The answer the button goes with.
  public init(
    answers: [Answer], picked: ID?, phase: Phase,
    on place: NessaAnswerBarPlace = .page,
    onPick: @escaping (ID) -> Void, onGo: @escaping () -> Void, onUndo: @escaping () -> Void
  ) {
    self.answers = answers
    self.picked = picked
    self.phase = phase
    self.place = place
    self.onPick = onPick
    self.onGo = onGo
    self.onUndo = onUndo
  }

  public var body: some View {
    if place == .page {
      line.padding(NessaSpacing.xxs).modifier(MessagesGlass())
    } else {
      line
    }
  }

  private var line: some View {
    Group {
      switch phase {
      case .choosing:
        ViewThatFits(in: .horizontal) {
          HStack(spacing: NessaSpacing.xxs) {
            goButton
            letters
          }
          // The cards above pick as well, so a crowd of answers gives up its letters first.
          goButton
        }
      case .held(let id):
        HStack(spacing: NessaSpacing.xs) {
          Text("Sending \(Text(letter(of: id)).fontWeight(.semibold))")
            .foregroundStyle(NessaColor.ink)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, NessaSpacing.md)
          Button(action: onUndo) {
            Text("Undo")
              .fontWeight(.semibold)
              .foregroundStyle(NessaColor.ink)
              .padding(.horizontal, NessaSpacing.md)
              .frame(minHeight: metrics.minTapTarget)
              .background(NessaColor.control, in: Capsule())
              .contentShape(Capsule())
          }
          .buttonStyle(.nessaPress)
        }
      case .sending:
        Text("Sending…")
          .foregroundStyle(NessaColor.quietInk)
          .frame(maxWidth: .infinity, minHeight: metrics.minTapTarget)
      }
    }
    .transition(.opacity)
    .animation(reduceMotion ? nil : NessaMotion.standard(), value: phase)
    .nessaFont(.text)
    // One line of a set height: past this size the words would no longer fit in it.
    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
  }

  private var going: Int? {
    answers.firstIndex { $0.id == picked }
  }

  private func letter(of id: ID) -> String {
    answers.firstIndex { $0.id == id }.map(NessaOptionLetter.at) ?? ""
  }

  private var goButton: some View {
    Button(action: onGo) {
      Group {
        if let going {
          let letter = NessaOptionLetter.at(going)
          Text("Go with \(Text(letter).fontWeight(.semibold))")
            .accessibilityLabel("Go with \(letter), \(answers[going].title)")
        } else {
          Text("Pick an answer")
        }
      }
      .lineLimit(1)
      .foregroundStyle(going == nil ? NessaColor.quietInk : MessagesStyle.outgoingInk)
      .padding(.horizontal, NessaSpacing.sm)
      .frame(
        minWidth: NessaAnswerBarStyle.leastGoWidth, idealWidth: NessaAnswerBarStyle.leastGoWidth,
        maxWidth: .infinity, minHeight: metrics.minTapTarget
      )
      .background(
        going == nil
          ? AnyShapeStyle(NessaColor.control) : AnyShapeStyle(MessagesStyle.outgoingFill),
        in: Capsule())
      .contentShape(Capsule())
    }
    .buttonStyle(NessaPressStyle(dimsDisabled: false))
    .disabled(going == nil)
  }

  private var letters: some View {
    HStack(spacing: 0) {
      ForEach(Array(answers.enumerated()), id: \.element.id) { index, answer in
        let isPicked = answer.id == picked
        Button { onPick(answer.id) } label: {
          Text(NessaOptionLetter.at(index))
            .fontWeight(.semibold)
            .foregroundStyle(isPicked ? NessaColor.ground : NessaColor.quietInk)
            .frame(width: NessaAnswerBarStyle.letter, height: NessaAnswerBarStyle.letter)
            .background(isPicked ? NessaColor.ink : .clear, in: Circle())
            .frame(width: metrics.minTapTarget, height: metrics.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.nessaPress)
        .accessibilityLabel("\(NessaOptionLetter.at(index)), \(answer.title)")
        .accessibilityAddTraits(isPicked ? .isSelected : [])
      }
    }
  }
}

private enum NessaAnswerBarStyle {
  static let leastGoWidth: CGFloat = 132
  static let letter: CGFloat = 34
}

// MARK: - Previews

private struct NessaAnswerBarPreview: View {
  @State private var picked: String? = "a"
  @State private var held = false
  private let answers: [NessaAnswerBar<String>.Answer] = [
    .init(id: "a", title: "Keep it"), .init(id: "b", title: "Wait for the server schema update"),
    .init(id: "c", title: "Hide the rings"), .init(id: "d", title: "Ask me later"),
  ]

  var body: some View {
    VStack(spacing: NessaSpacing.md) {
      NessaAnswerBar(
        answers: answers, picked: picked,
        phase: held ? .held(picked ?? "a") : .choosing,
        onPick: { picked = $0 }, onGo: { held = true }, onUndo: { held = false })
      NessaAnswerBar(
        answers: answers, picked: nil, phase: .choosing, onPick: { _ in },
        onGo: {}, onUndo: {})
    }
    .padding(NessaSpacing.md)
    .background(NessaColor.ground)
  }
}

#Preview("AnswerBar — Dark") {
  NessaAnswerBarPreview().preferredColorScheme(.dark)
}

#Preview("AnswerBar — Light") {
  NessaAnswerBarPreview().preferredColorScheme(.light)
}
