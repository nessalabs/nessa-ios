import NessaDesignSystem
import SwiftUI
import UniformTypeIdentifiers

#if os(iOS)
  import PhotosUI
  import UIKit
#endif

struct MessageComposer: View {
  @Binding var draft: String
  @Binding var reply: MessageReply?
  @Binding var attachments: [DraftAttachment]
  @State private var preparation: Task<Void, Never>?
  @State private var preparationID = UUID()
  @State private var preparing = false
  @State private var filesPresented = false
  @State private var pickerError: String?
  #if os(iOS)
    @State private var cameraPresented = false
    @State private var photosPresented = false
    @State private var photoSelection: [PhotosPickerItem] = []
  #endif
  let recipient: String
  var dictation: DictationViewModel
  let sending: Bool
  let connected: Bool
  let attachmentPolicy: AttachmentPolicy
  /// Whether what is sent can carry photos and files. Where only words go, none are offered.
  var takesAttachments = true
  var submissionAllowed = true
  var submissionUnavailableReason: String? = nil
  var placeholder: String? = nil
  var autoFocus = false
  /// Lights the composer's rim while the agent is answering.
  var working = false
  /// Stops the turn the agent is working on. While set, an empty composer's trailing button
  /// is Stop in place of dictation; typing brings back Send.
  var onStop: (() -> Void)? = nil
  var stopAvailable = true
  /// Sending takes the person somewhere else (home's composer opens the chat it starts), so
  /// the keyboard goes down with the send. Left up, SwiftUI hands focus back to this field
  /// when the person returns, and the keyboard rises over a screen with nothing to type in.
  var endsEditingOnSend = false
  /// Mirrors whether this field holds the keyboard, for a screen that hands the keyboard on to
  /// the composer of the screen a send opens (Home turning into the chat it starts).
  var keyboardUp: Binding<Bool>? = nil
  /// One line that grows, or the tall box of a screen that is all about its message.
  enum Layout { case bar, box }
  var layout = Layout.bar
  /// For a screen with a send button of its own, which stands in for the box's: whether what is
  /// written can be sent now.
  var readyToSend: Binding<Bool>? = nil
  /// Offers something to name in the message; only the box has room for it.
  var onMention: (() -> Void)? = nil
  let onSend: () -> Void
  /// What was in the field as dictation began; the spoken words follow it.
  @State private var typed = ""
  @FocusState private var focused: Bool
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private enum Trailing: Equatable { case busy, dictate, stop, send }
  private var trailing: Trailing {
    if preparing || dictation.state == .finishing { return .busy }
    if dictation.active { return .dictate }
    if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && attachments.isEmpty {
      return onStop == nil ? .dictate : .stop
    }
    return .send
  }
  private func send() {
    if endsEditingOnSend {
      focused = false
      NessaKeyboard.dismiss()
    }
    onSend()
  }
  private var sendAvailable: Bool { !sending && !preparing && connected && submissionAllowed }
  var body: some View {
    VStack(spacing: NessaSpacing.xs) {
      if let submissionUnavailableReason {
        Text(submissionUnavailableReason).font(MessagesStyle.caption)
          .foregroundStyle(MessagesStyle.secondary)
          .padding(.horizontal, MessagesStyle.horizontal)
      }
      if !attachments.isEmpty {
        DraftAttachmentsTray(attachments: $attachments, sending: sending)
          .transition(.move(edge: .bottom).combined(with: .opacity))
      }
      Group {
        switch layout {
        case .bar: bar
        case .box: box
        }
      }.foregroundStyle(MessagesStyle.foreground)
        .padding(.horizontal, MessagesStyle.horizontal)
        .padding(.bottom, MessagesStyle.bottomInset)
    }
    .animation(reduceMotion ? nil : NessaMotion.enter, value: attachments.isEmpty)
    .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.7), trigger: sending) { old, new in
      !old && new
    }
    .fileImporter(
      isPresented: $filesPresented,
      allowedContentTypes: attachmentPolicy.allowsFiles ? [.item] : [.image],
      allowsMultipleSelection: true
    ) { result in
      startPreparation {
        do {
          for url in try result.get() {
            guard !Task.isCancelled else { return }
            add(try await PhotoProcessing.loadFile(url))
          }
        } catch {
          if !Task.isCancelled { pickerError = error.localizedDescription }
        }
      }
    }
    .onDisappear {
      cancelPreparation()
      dictation.cancel()
      // A composer gone back from keeps no keyboard up over the screen under it. (One whose
      // screen is only covered gets its focus back on return: see `endsEditingOnSend`.)
      focused = false
    }
    .onChange(of: dictation.transcriptRevision) { _, _ in
      if !dictation.transcript.isEmpty { draft = typed + dictation.transcript }
    }
    .onChange(of: dictation.active) { _, active in
      guard active else { return }
      typed = draft.isEmpty || draft.last?.isWhitespace == true ? draft : draft + " "
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .background || (phase != .active && dictation.state != .requesting) {
        dictation.cancel()
      }
    }
    .onChange(of: autoFocus, initial: true) { _, value in if value { focused = true } }
    .onChange(of: trailing == .send && sendAvailable, initial: true) { _, ready in
      readyToSend?.wrappedValue = ready
    }
    .onChange(of: focused, initial: true) { _, value in keyboardUp?.wrappedValue = value }
    .onChange(of: reply?.id) { _, _ in if autoFocus { focused = true } }
    .alert(
      "Attachment",
      isPresented: Binding(get: { pickerError != nil }, set: { if !$0 { pickerError = nil } })
    ) {
      Button("OK") { pickerError = nil }
    } message: {
      Text(pickerError ?? "")
    }
    .alert(
      "Dictation",
      isPresented: Binding(
        get: { dictation.error != nil }, set: { if !$0 { dictation.error = nil } })
    ) {
      Button("OK") { dictation.error = nil }
    } message: {
      Text(dictation.error ?? "")
    }
    #if os(iOS)
      .photosPicker(
        isPresented: $photosPresented, selection: $photoSelection,
        maxSelectionCount: max(1, attachmentPolicy.maximumCount - attachments.count),
        matching: .images
      )
      .onChange(of: photoSelection) { _, selection in
        guard !selection.isEmpty else { return }
        startPreparation {
          for item in selection {
            guard !Task.isCancelled else { return }
            do {
              guard let raw = try await item.loadTransferable(type: Data.self)
              else { throw NessaGatewayError.rejected("This photo could not be loaded.") }
              guard !Task.isCancelled else { return }
              add(try await PhotoProcessing.prepare(raw, name: "Photo.jpg"))
            } catch {
              if !Task.isCancelled { pickerError = error.localizedDescription }
            }
          }
          photoSelection = []
        }
      }
      .sheet(isPresented: $cameraPresented) {
        CameraPicker { data in
          startPreparation {
            do { add(try await PhotoProcessing.prepare(data, name: "Camera.jpg")) } catch {
              if !Task.isCancelled { pickerError = error.localizedDescription }
            }
          }
        }.ignoresSafeArea()
      }
    #endif
  }
  private var bar: some View {
    HStack(alignment: .bottom, spacing: NessaSpacing.sm) {
      attach {
        // As tall as the message field beside it, so the two share a centre line.
        NessaIcon(.plus)
          .frame(width: MessagesStyle.composerHeight, height: MessagesStyle.composerHeight)
          .contentShape(Circle())
          .messagesGlass()
      }
      HStack(alignment: .bottom, spacing: NessaSpacing.xs) {
        field.font(MessagesStyle.body).lineLimit(1...6)
          .padding(.vertical, NessaSpacing.sm)
        Group {
          switch trailing {
          case .busy: busyMark
          case .dictate: dictateButton
          case .stop: stopButton
          case .send: sendButton(MessagesStyle.sendButton)
          }
        }
        .frame(height: MessagesStyle.composerHeight)
        .animation(reduceMotion ? nil : NessaMotion.morph, value: trailing)
        .animation(reduceMotion ? nil : NessaMotion.standard(), value: sendAvailable)
      }
        // The button at the end brings its own room.
        .padding(.leading, NessaSpacing.md).padding(.trailing, NessaSpacing.xs)
        .frame(minHeight: MessagesStyle.composerHeight).messagesComposerSurface()
    }
  }
  private var box: some View {
    VStack(alignment: .leading, spacing: NessaSpacing.xs) {
      field.font(WorkStartStyle.boxText).lineLimit(2...8)
        .padding(.horizontal, NessaSpacing.md)
        .padding(.top, NessaSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
      HStack(spacing: 0) {
        attach {
          NessaIcon(.plus, size: WorkStartStyle.boxTool).foregroundStyle(MessagesStyle.secondary)
            .frame(width: MessagesStyle.controlHeight, height: MessagesStyle.controlHeight)
            .contentShape(Rectangle())
        }
        if let onMention {
          Button(action: onMention) {
            Text(verbatim: "@").font(WorkStartStyle.mention)
              .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
              .foregroundStyle(MessagesStyle.secondary)
              .frame(width: MessagesStyle.controlHeight, height: MessagesStyle.controlHeight)
              .contentShape(Rectangle())
          }
          .buttonStyle(.nessaPress)
          .disabled(sending || dictation.active)
          .accessibilityLabel("Mention a file or issue")
        }
        Spacer(minLength: 0)
        Group {
          if preparing || dictation.state == .finishing { busyMark } else { dictateButton }
        }
        .frame(width: MessagesStyle.controlHeight, height: MessagesStyle.controlHeight)
        if readyToSend == nil {
          sendButton(WorkStartStyle.send, ready: trailing == .send)
            .padding(.horizontal, NessaSpacing.xs)
        }
      }
      .padding(.horizontal, NessaSpacing.xxs)
      .padding(.bottom, NessaSpacing.xs)
      .animation(reduceMotion ? nil : NessaMotion.standard(), value: trailing)
    }
    .workStartBox()
  }
  private var field: some View {
    TextField(placeholder ?? "Message \(recipient)", text: $draft, axis: .vertical)
      .focused($focused)
      .disabled(dictation.active)
  }
  @ViewBuilder private func attach(@ViewBuilder _ label: () -> some View) -> some View {
    if takesAttachments {
      Menu {
        #if os(iOS)
          Button("Camera", systemImage: "camera") {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
              cameraPresented = true
            } else {
              pickerError =
                "Camera is unavailable on this device. Choose Photos or Add Files instead."
            }
          }
          Button("Photos", systemImage: "photo.on.rectangle") { photosPresented = true }
        #endif
        Button("Add Files", systemImage: "doc") { filesPresented = true }
      } label: {
        label()
      }.buttonStyle(.nessaPress)
        .disabled(sending || dictation.active || preparing).accessibilityLabel("Message actions")
    }
  }
  private var busyMark: some View {
    ProgressView().accessibilityLabel(preparing ? "Preparing photos" : "Finishing dictation")
      .transition(.scale(scale: MessagesStyle.swapScale).combined(with: .opacity))
  }
  private var dictateButton: some View {
    Button {
      dictation.toggle()
    } label: {
      // The two glyphs cross-fade as dictation starts and stops.
      ZStack {
        if dictation.active {
          Image(systemName: "stop.circle.fill").font(MessagesStyle.icon).transition(.opacity)
        } else {
          NessaIcon(.wave).transition(.opacity)
        }
      }
      .animation(reduceMotion ? nil : NessaMotion.standard(), value: dictation.active)
      .foregroundStyle(dictation.active ? MessagesStyle.danger : MessagesStyle.secondary)
      .frame(width: MessagesStyle.controlHeight, height: MessagesStyle.controlHeight)
      .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
    .disabled(sending || dictation.state == .finishing)
    .accessibilityLabel(dictation.active ? "Stop dictation" : "Dictate message")
    .transition(.scale(scale: MessagesStyle.swapScale).combined(with: .opacity))
  }
  private var stopButton: some View {
    Button {
      onStop?()
    } label: {
      RoundedRectangle(cornerRadius: MessagesStyle.stopGlyphRadius, style: .continuous)
        .fill(MessagesStyle.background)
        .frame(width: MessagesStyle.stopGlyph, height: MessagesStyle.stopGlyph)
        .frame(width: MessagesStyle.sendButton, height: MessagesStyle.sendButton)
        .background(
          stopAvailable
            ? AnyShapeStyle(MessagesStyle.foreground) : AnyShapeStyle(MessagesStyle.control),
          in: Circle())
    }.buttonStyle(NessaPressStyle(scale: MessagesStyle.sendPressScale))
      .disabled(!stopAvailable)
      .accessibilityLabel("Stop")
      .transition(.scale(scale: MessagesStyle.swapScale).combined(with: .opacity))
  }
  private func sendButton(_ size: CGFloat, ready: Bool = true) -> some View {
    let ready = ready && sendAvailable
    return Button(action: send) {
      Image(systemName: "arrow.up").font(MessagesStyle.title)
        // Its circle keeps one size.
        .dynamicTypeSize(.large)
        .foregroundStyle(ready ? MessagesStyle.outgoingInk : MessagesStyle.secondary)
        .frame(width: size, height: size)
        .background(
          ready ? AnyShapeStyle(MessagesStyle.outgoingFill) : AnyShapeStyle(MessagesStyle.control),
          in: Circle())
    }.buttonStyle(NessaPressStyle(scale: MessagesStyle.sendPressScale)).disabled(!ready)
      .accessibilityLabel("Send message")
      .accessibilityHint(submissionUnavailableReason ?? "")
      .transition(.scale(scale: MessagesStyle.swapScale).combined(with: .opacity))
  }
  private func cancelPreparation() {
    preparationID = UUID()
    preparation?.cancel()
    preparation = nil
    preparing = false
  }
  private func startPreparation(_ operation: @escaping @MainActor () async -> Void) {
    cancelPreparation()
    let id = preparationID
    preparing = true
    preparation = Task {
      await operation()
      if preparationID == id {
        preparing = false
        preparation = nil
      }
    }
  }
  private func add(_ attachment: DraftAttachment) {
    guard !sending, !Task.isCancelled else { return }
    do { try attachmentPolicy.validate(attachments + [attachment]) } catch {
      pickerError = error.localizedDescription
      return
    }
    attachments.append(attachment)
  }
}
