import NessaDesignSystem
import SwiftUI

#if os(iOS)
  import UIKit
#endif

/// One changed file, and the person’s notes on its lines. The next file takes this one's place,
/// so going back always leads to the list.
struct ChangedFileScreen: View {
  let context: WorkContext
  let chat: String
  let path: String

  var body: some View {
    ChangedFileReader(context: context, chat: chat, path: path).id(path)
  }
}

private struct ChangedFileReader: View {
  private let context: WorkContext
  private let path: String
  @State private var review: ChangeReview
  /// The note being written, and the line it was started on: a tap on another line takes the
  /// note from the one to the other.
  @State private var editing: UUID?
  @State private var anchor: Int?
  @Environment(\.nessaScreenPlacement) private var column
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  init(context: WorkContext, chat: String, path: String) {
    self.context = context
    self.path = path
    _review = State(
      initialValue: context.reviews.review(
        of: chat, on: context.gateway.rawValue, port: context.work.changes))
  }

  private var file: ChangedFile? { review.file(path) }
  private var name: String { path.split(separator: "/").last.map(String.init) ?? path }
  private var next: ChangedFile? { review.order.next(after: path, reviewed: review.reviewed) }

  var body: some View {
    WorkScreen(title: name, detail: detail, actions: actions) {
      content
    } foot: {
      if editing == nil, file != nil { foot }
    }
    .follows(review, in: context)
    .task(id: file?.sides) {
      await review.load(path)
      if let next, !Task.isCancelled { await review.prepare(next.path) }
    }
    .onChange(of: file?.sides) { _, _ in
      anchor = editing.flatMap { review.places[$0]?.ids.lowerBound }
    }
    .onDisappear {
      editing = nil
      review.tidyNotes()
    }
    .sensoryFeedback(.selection, trigger: anchor) { _, anchor in anchor != nil }
    .sensoryFeedback(.success, trigger: isReviewed) { _, reviewed in reviewed }
  }

  private var detail: String? {
    guard let index = review.order.index(of: path) else { return nil }
    let place = "\(index + 1) of \(review.order.files.count)"
    guard column == .detail, let folder = file?.folder, !folder.isEmpty else { return place }
    return "\(place), \(folder)"
  }

  // MARK: The lines

  @ViewBuilder private var content: some View {
    if let list = review.list, let empty = ChangesCopy.empty(list) {
      WorkNotice(empty, action: ("Read again", readAgain))
    } else if review.list != nil, file == nil {
      WorkNotice("This file has no changes anymore")
    } else if review.list == nil, let failure = review.failure {
      WorkNotice(ChangesCopy.reason(failure), action: ("Try again", readAgain))
    } else {
      switch review.state(of: path) {
      case .code: code
      case .loading: LoadedView(state: Loaded<Int>.loading, retry: {}) { _ in EmptyView() }
      case .nothing(let reason): WorkNotice(reason)
      case .failed(let error): WorkNotice(ChangesCopy.reason(error), action: ("Try again", readAgain))
      }
    }
  }

  @ViewBuilder private var code: some View {
    if let code = review.code(of: path) {
      let notes = review.notes(in: path)
      let ends = Dictionary(
        grouping: notes.filter { review.places[$0.id] != nil },
        by: { review.places[$0.id]?.ids.upperBound ?? 0 })
      CodeLinesView(
        code: Binding(get: { review.code(of: path) ?? code }, set: { review.setCode($0, of: path) }),
        noted: notes.compactMap { review.places[$0.id] }, writing: editing, onTap: tap
      ) {
        VStack(alignment: .leading, spacing: 0) {
          if let old = file?.oldPath {
            Text("Moved from \(old)")
              .font(WorkStyle.group).foregroundStyle(WorkStyle.faintInk)
              .padding(.horizontal, WorkStyle.horizontal)
              .padding(.bottom, NessaSpacing.xs)
          }
          ForEach(notes.filter { review.places[$0.id] == nil }) { note in
            box(note, lost: true)
          }
        }
      } under: { line in
        if let notes = ends[line.id] {
          ForEach(notes) { box($0) }
        }
      }
    }
  }

  private func box(_ note: ChangeNote, lost: Bool = false) -> some View {
    ChangeNoteBox(
      note: note, lost: lost, editing: editing == note.id,
      write: { review.write($0, in: note.id) },
      edit: { edit(note.id) },
      done: finish,
      remove: {
        animated {
          if editing == note.id { editing = nil }
          review.remove(note.id)
        }
      }
    )
    .id(note.id)
  }

  private func tap(_ line: CodeLine) {
    let there = review.note(on: line, in: path)
    if let editing {
      if let there, there != editing {
        edit(there)
      } else {
        if there == editing { anchor = line.id }
        review.move(editing, from: anchor ?? line.id, to: line.id)
      }
    } else if let there {
      edit(there)
    } else {
      animated {
        editing = review.startNote(on: line, in: path)
        anchor = editing == nil ? nil : line.id
      }
    }
  }

  private func edit(_ id: UUID) {
    animated {
      editing = id
      anchor = review.places[id]?.ids.lowerBound
      review.tidyNotes(except: id)
    }
  }

  private func finish() {
    animated {
      editing = nil
      anchor = nil
      review.tidyNotes()
    }
  }

  private func animated(_ change: () -> Void) {
    withAnimation(reduceMotion ? nil : NessaMotion.enter, change)
  }

  // MARK: The actions

  private var isReviewed: Bool { file.map(review.reviewed) ?? false }
  private func toggleReviewed() {
    guard let file else { return }
    withAnimation(reduceMotion ? nil : NessaMotion.morph) {
      review.mark([file], reviewed: !isReviewed)
    }
  }
  private func show(_ file: ChangedFile?) {
    guard let file else { return }
    context.replace(.changedFile(chat: review.chat, path: file.path))
  }
  private func readAgain() { Task { await review.readAgain(path) } }

  @ViewBuilder private var foot: some View {
    if column == .detail {
      ReviewFoot(context: context, review: review)
    } else {
      HStack(spacing: NessaSpacing.xs) {
        Button(action: toggleReviewed) { NessaIcon(.check, weight: ReviewStyle.markStroke) }
          .buttonStyle(WorkRoundButtonStyle(lit: isReviewed))
          .accessibilityLabel("Reviewed")
          .accessibilityAddTraits(isReviewed ? [.isToggle, .isSelected] : .isToggle)
        Button(review.writtenCount > 0 ? ChangesCopy.send(review.writtenCount) : "Ask for a change") {
          context.open(.changeNotes(chat: review.chat))
        }
        .buttonStyle(WorkButtonStyle(primary: review.writtenCount > 0))
        Button { show(next) } label: { NessaIcon(.chevronRight) }
          .buttonStyle(WorkRoundButtonStyle())
          .disabled(next == nil)
          .accessibilityLabel("Next file")
      }
      .workFoot()
    }
  }

  private var actions: [NessaAction] {
    guard file != nil else { return [] }
    let index = review.order.index(of: path) ?? 0
    let more = NessaAction(
      "More", icon: .more,
      menu: [
        NessaAction("Previous file", icon: .chevronLeft, enabled: index > 0) {
          show(review.order.files[max(index - 1, 0)])
        },
        NessaAction("Show the whole file", icon: .file, enabled: review.code(of: path) != nil) {
          guard var code = review.code(of: path) else { return }
          code.openAll()
          review.setCode(code, of: path)
        },
        NessaAction("Copy path", icon: .copy) {
          #if os(iOS)
            UIPasteboard.general.string = path
          #endif
        },
        NessaAction("Read again", icon: .reload, run: readAgain),
      ])
    guard column == .detail else { return [more] }
    return [
      NessaAction("Reviewed", icon: .check, chosen: isReviewed, run: toggleReviewed),
      NessaAction("Next file", icon: .chevronRight, enabled: next != nil) { show(next) },
      more,
    ]
  }
}
