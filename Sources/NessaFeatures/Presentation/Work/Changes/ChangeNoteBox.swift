import NessaDesignSystem
import SwiftUI

/// A person's note under the lines it is about. It keeps what is typed itself and hands it on in
/// pauses, so typing redraws this box and not the code around it.
struct ChangeNoteBox: View {
  let note: ChangeNote
  /// Its lines are gone from the file.
  let lost: Bool
  let editing: Bool
  let write: (String) -> Void
  let edit: () -> Void
  let done: () -> Void
  let remove: () -> Void
  @State private var text: String
  @FocusState private var focused: Bool

  init(
    note: ChangeNote, lost: Bool, editing: Bool, write: @escaping (String) -> Void,
    edit: @escaping () -> Void, done: @escaping () -> Void, remove: @escaping () -> Void
  ) {
    self.note = note
    self.lost = lost
    self.editing = editing
    self.write = write
    self.edit = edit
    self.done = done
    self.remove = remove
    _text = State(initialValue: note.text)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.xs) {
      Text(lost ? "Your note on lines that changed since" : "Your note on \(note.lines)")
        .font(WorkStyle.group)
        .foregroundStyle(WorkStyle.faintInk)
      if lost {
        Text(note.quote.first ?? "").font(ReviewStyle.quote).foregroundStyle(WorkStyle.quietInk)
          .lineLimit(1)
      }
      if editing {
        TextField("What should change?", text: $text, axis: .vertical)
          .focused($focused)
          .lineLimit(1...8)
          .font(ReviewStyle.noteText)
          .onAppear { focused = true }
          .onChange(of: text) { before, text in if before.isEmpty || text.isEmpty { write(text) } }
          .task(id: text) {
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { write(text) }
          }
          .onDisappear { write(text) }
        HStack(spacing: NessaSpacing.lg) {
          Spacer(minLength: 0)
          Button("Remove", action: remove).foregroundStyle(WorkStyle.quietInk)
          Button("Done") {
            write(text)
            done()
          }
          .fontWeight(.semibold)
        }
        .font(ReviewStyle.noteText)
        .lineLimit(1)
        .frame(minHeight: ReviewStyle.noteButtonHeight)
        .buttonStyle(.nessaPress)
      } else {
        Text(text).font(ReviewStyle.noteText).fixedSize(horizontal: false, vertical: true)
      }
    }
    .foregroundStyle(WorkStyle.ink)
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, NessaSpacing.md)
    .padding(.vertical, NessaSpacing.sm)
    .background(
      WorkStyle.fieldFill,
      in: RoundedRectangle(cornerRadius: ReviewStyle.noteRadius, style: .continuous)
    )
    .contentShape(Rectangle())
    .onTapGesture { if !editing { edit() } }
    .accessibilityElement(children: editing ? .contain : .combine)
    .accessibilityAddTraits(editing ? [] : .isButton)
    .padding(.leading, ReviewStyle.noteLeading)
    .padding(.trailing, NessaSpacing.sm)
    .padding(.vertical, NessaSpacing.xs)
    .transition(.opacity)
  }
}
