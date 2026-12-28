import NessaDesignSystem
import SwiftUI

/// Hands a chat to another person by their username. A screen of a chat presents it.
struct HandOffSheet: View {
  let context: WorkContext
  let chat: String
  @State private var person = ""
  @State private var busy = false
  /// Why the last try handed nothing over.
  @State private var said: String?
  @FocusState private var typing: Bool
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    let person = HandoffCopy.username(person)
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: NessaSpacing.sm) {
          TextField("Username", text: $person)
            .font(WorkStyle.body)
            .foregroundStyle(WorkStyle.ink)
            .focused($typing)
            .autocorrectionDisabled()
            #if os(iOS)
              .textInputAutocapitalization(.never)
              .textContentType(.username)
            #endif
            .submitLabel(.send)
            .onSubmit(handOff)
            .disabled(busy)
            .padding(.horizontal, NessaSpacing.sm)
            .frame(minHeight: WorkStyle.fieldHeight)
            .background(
              WorkStyle.fieldFill,
              in: RoundedRectangle(cornerRadius: WorkStyle.fieldRadius, style: .continuous))
          Text(said ?? "The chat and its messages. Files stay here.")
            .font(WorkStyle.rowDetail)
            .foregroundStyle(WorkStyle.quietInk)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(WorkStyle.horizontal)
      }
      .scrollBounceBehavior(.basedOnSize)
      .background(NessaColor.background)
      .navigationTitle("Hand off this chat")
      .nessaInlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button(busy ? "Handing off…" : "Hand Off", action: handOff)
            .disabled(busy || person.isEmpty)
        }
      }
    }
    .presentationDetents([.medium])
    .preferredColorScheme(.dark)
    .interactiveDismissDisabled(busy)
    .onAppear { typing = true }
  }

  private func handOff() {
    let person = HandoffCopy.username(person)
    guard !busy, !person.isEmpty else { return }
    busy = true
    said = nil
    Task {
      defer { busy = false }
      do {
        guard let port = context.work.handoffs else { throw WorkRefusal.notOffered }
        let outcome = try await port.start(chat: chat, to: person)
        if let stays = outcome.stays {
          said = HandoffCopy.sentence(stays, about: person)
        } else {
          dismiss()
        }
      } catch {
        said = HandoffCopy.failure(error)
      }
    }
  }
}
