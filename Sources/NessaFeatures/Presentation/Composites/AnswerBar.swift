import NessaDesignSystem
import SwiftUI

/// Answers a decision wherever it is shown, on its page or on a card: goes with the answer
/// picked, leaves a moment to take it back, then sends it. A failure is said here,
/// and the decision can be answered again.
struct AnswerBar: View {
  /// How long an answer can be taken back before it is sent. Short, since a run of
  /// questions waits it out each time.
  static let undoTime = Duration.seconds(1)

  let answers: [NessaAnswerBar<String>.Answer]
  let picked: String?
  var place = NessaAnswerBarPlace.page
  /// An answer was gone with: until it is taken back or fails, nothing else is picked.
  @Binding var isBusy: Bool
  let onPick: (String) -> Void
  /// Takes the answer gone with and returns the one to send; nil while a further question of
  /// the same decision is still open.
  var onGo: (String) -> String? = { $0 }
  let onSend: (String) async -> DecisionAnswer
  @State private var held: Held?
  /// On its way, and from then on: the question goes once its answer is taken, and must not look
  /// open again before it has.
  @State private var sending = false
  @State private var failure: String?
  @Environment(\.scenePhase) private var scenePhase

  private struct Held: Equatable {
    let id = UUID()
    let answer: String
  }

  var body: some View {
    NessaAnswerBar(
      answers: answers, picked: picked, phase: phase, on: place,
      onPick: onPick, onGo: go, onUndo: { held = nil }
    )
    .onChange(of: phase != .choosing) { _, busy in isBusy = busy }
    .task(id: held) {
      guard held != nil, (try? await Task.sleep(for: Self.undoTime)) != nil else { return }
      sendHeld()
    }
    // Gone with is gone with: leaving it or the app only ends the time to take it back.
    .onDisappear(perform: sendHeld)
    .onChange(of: scenePhase) { _, phase in if phase == .background { sendHeld() } }
    .sensoryFeedback(.selection, trigger: picked)
    .answerFailureAlert($failure)
  }

  private var phase: NessaAnswerBar<String>.Phase {
    if sending { return .sending }
    guard let held else { return .choosing }
    return .held(held.answer)
  }

  private func go() {
    guard held == nil, !sending, let answer = picked, let sent = onGo(answer) else {
      return
    }
    held = Held(answer: sent)
  }

  private func sendHeld() {
    guard let answer = held?.answer else { return }
    held = nil
    sending = true
    Task {
      if case .failed(let words) = await onSend(answer) {
        sending = false
        failure = words
      }
    }
  }
}
