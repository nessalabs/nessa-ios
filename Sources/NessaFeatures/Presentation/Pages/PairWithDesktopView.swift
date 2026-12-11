import NessaDesignSystem
import SwiftUI

#if os(iOS)
  import AVFoundation
  import UIKit
#endif

/// Pair this phone with a desktop: sign in to the person's Nessa account and
/// pick one of their Macs, or point the camera at the orb in Settings ›
/// Linked devices › Pair a device on the Mac, or type the code beside it.
/// Either way the Mac's owner then approves the phone there.
struct PairWithDesktopView: View {
  var store: DesktopLinkViewModel
  var cloud: NessaCloudViewModel
  @State private var typed = ""
  /// The person chose the code over their Nessa account.
  @State private var scanInstead = false
  @State private var showManualEntry = false
  @State private var camera: CameraState = .asking
  @State private var orbSpotted = false
  /// Bumped each time the camera reads a full code, for the lock-on haptic.
  @State private var codeReads = 0
  @State private var spottedClearTask: Task<Void, Never>?
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  #if os(iOS)
    @State private var reader = CameraOrbReader()
  #endif

  enum CameraState { case asking, ready, denied }

  var body: some View {
    ScrollView {
      VStack(spacing: NessaSpacing.lg) {
        Group {
          switch store.phase {
          case .idle, .failed:
            if showsCloud {
              // A sign-in or listing still under way lands nowhere, so it cannot
              // start connecting behind the camera; an account failure is not
              // shown as the code's.
              CloudPairingSection(cloud: cloud, link: store) {
                cloud.reset()
                store.reset()
                scanInstead = true
              }
            } else {
              scanning
            }
          case .finding:
            stage(
              icon: "wifi",
              title: "Looking for your Mac…",
              detail: "Make sure Nessa is open on the same Wi-Fi network.",
              step: (current: 0, total: 3))
          case .choosing(let found):
            choosing(found)
          case .enrolling(let gateway):
            stage(
              icon: "laptopcomputer",
              title: "Connecting to \(gateway.name)…",
              detail: "Verifying pairing code and setting up an encrypted link.",
              step: (current: 1, total: 3))
          case .approving(let gateway):
            stage(
              icon: "checkmark.shield",
              title: "Approve on \(gateway.name)",
              detail: "On your Mac, click Approve in the Pair a device window to finish.",
              step: (current: 2, total: 3))
          case .introducing(let gateway):
            stage(
              icon: "laptopcomputer",
              title: "Connecting to \(gateway.name)…",
              detail: "Reaching your Mac through your Nessa account.",
              step: (current: 1, total: 3))
          case .confirming(let gateway, let fingerprint):
            confirming(gateway, fingerprint: fingerprint)
          case .linked(let desktop):
            linked(desktop)
          }
        }
        .transition(.opacity)
      }
      .animation(reduceMotion ? nil : PairingStyle.stepAnimation, value: phaseKey)
      .padding(.horizontal, MessagesStyle.horizontal)
      .padding(.vertical, NessaSpacing.md)
    }
    .scrollDismissesKeyboard(.interactively)
    .messagesScrollEdges()
    .messagesBar(edge: .top) { header.messagesHeaderGrain() }
    .foregroundStyle(MessagesStyle.foreground)
    .messagesAmbientGround()
    // The camera is asked for only once the person chose the code.
    .task(id: showsCloud) {
      if showsCloud {
        #if os(iOS)
          reader.stop()
        #endif
      } else {
        await startCamera()
      }
    }
    .onAppear { if cloud.available { cloud.start() } }
    .onDisappear {
      spottedClearTask?.cancel()
      #if os(iOS)
        reader.stop()
      #endif
      if store.busy { store.reset() }
      cloud.reset()
    }
    .sensoryFeedback(.impact(weight: .medium), trigger: codeReads)
    .sensoryFeedback(.success, trigger: phaseKey) { _, key in key == "linked" }
    .sensoryFeedback(.error, trigger: phaseKey) { _, key in key == "failed" }
    .onChange(of: phaseKey) { _, key in
      #if os(iOS)
        // Not on a failure: the Mac still shows the same orb, which would be
        // read and sent again at once. Scanning resumes from "Scan again".
        if key == "idle" {
          orbSpotted = false
          if camera == .ready && !showsCloud { start() }
        } else {
          orbSpotted = false
          reader.stop()
        }
      #else
        _ = key
      #endif
    }
  }

  private var phaseKey: String {
    switch store.phase {
    case .idle: return "idle"
    case .finding: return "finding"
    case .choosing: return "choosing"
    case .enrolling: return "enrolling"
    case .approving: return "approving"
    case .introducing: return "introducing"
    case .confirming: return "confirming"
    case .linked: return "linked"
    case .failed: return "failed"
    }
  }

  /// Pairing through the Nessa account is offered first, when this build has it.
  private var showsCloud: Bool { cloud.available && !scanInstead }

  private var header: some View {
    HStack(spacing: NessaSpacing.sm) {
      Text("Pair with your Mac").font(AgentDetailsStyle.title)
        .accessibilityAddTraits(.isHeader)
      Spacer(minLength: NessaSpacing.xs)
      Button { dismiss() } label: {
        Image(systemName: "xmark").font(MessagesStyle.icon)
          .frame(width: MessagesStyle.controlHeight, height: MessagesStyle.controlHeight)
          .messagesGlass()
      }
      .buttonStyle(.nessaPress)
      .accessibilityLabel("Close pairing")
    }
    .frame(minHeight: MessagesStyle.controlHeight)
    .padding(.horizontal, MessagesStyle.horizontal)
    .padding(.top, NessaSpacing.sm)
  }

  @ViewBuilder private var scanning: some View {
    VStack(spacing: NessaSpacing.md) {
      cameraWindow

      VStack(spacing: NessaSpacing.xs) {
        if orbSpotted && phaseKey == "idle" {
          Text("Orb detected — hold steady…")
            .font(MessagesStyle.body.weight(.medium))
            .foregroundStyle(NessaColor.accentInk)
            .multilineTextAlignment(.center)
        } else {
          Text(
            "On your Mac, open Settings › Linked devices › Pair a device, then center the orb in the ring."
          )
          .font(MessagesStyle.body)
          .foregroundStyle(MessagesStyle.secondary)
          .multilineTextAlignment(.center)
        }
      }
      .animation(reduceMotion ? nil : NessaMotion.standard(), value: orbSpotted)

      if case .failed(let failure) = store.phase {
        PairingFailureCard(
          message: DesktopLinkViewModel.sentence(failure), action: "Scan again"
        ) { store.reset() }
      }

      if showManualEntry || camera == .denied {
        manualCodeEntry
          .transition(.opacity)
      } else {
        Button {
          withAnimation(reduceMotion ? nil : NessaMotion.standard()) {
            showManualEntry = true
          }
        } label: {
          Text("Enter code manually")
            .font(MessagesStyle.body)
            .foregroundStyle(MessagesStyle.secondary)
            .padding(.vertical, NessaSpacing.xs)
        }
        .buttonStyle(.nessaPress)
      }

      if cloud.available {
        PairingSecondaryButton("Use your Nessa account instead") {
          store.reset()
          scanInstead = false
          cloud.start()
        }
      }
    }
  }

  private var manualCodeEntry: some View {
    VStack(spacing: NessaSpacing.sm) {
      VStack(spacing: 0) {
        TextField("ABCD-2345", text: $typed)
          .font(PairingStyle.codeFont)
          .multilineTextAlignment(.center)
          .nessaCodeInput()
          .frame(maxWidth: .infinity, minHeight: MessagesStyle.controlHeight)
          .onChange(of: typed) { _, newValue in
            let formatted = OrbCode.formatDraft(newValue)
            if formatted != newValue { typed = formatted }
          }
          .onSubmit(submitTyped)
      }
      .nessaCard()

      Button(action: submitTyped) {
        Text("Pair with code").frame(maxWidth: .infinity)
      }
      .buttonStyle(.nessaPrimary)
      .disabled(OrbCode.parse(typed) == nil)
    }
  }

  @ViewBuilder private var cameraWindow: some View {
    let isActivelyScanning = camera == .ready && phaseKey == "idle"
    let shape = RoundedRectangle(cornerRadius: PairingStyle.windowRadius, style: .continuous)
    ZStack {
      shape.fill(MessagesStyle.control)
      switch camera {
      case .ready where phaseKey == "idle":
        #if os(iOS)
          CameraPreview(session: reader.session)
            .clipShape(shape)
        #endif
      case .ready, .asking:
        Image(systemName: "camera").font(MessagesStyle.icon)
          .foregroundStyle(MessagesStyle.secondary)
      case .denied:
        VStack(spacing: NessaSpacing.sm) {
          Image(systemName: "camera.fill")
            .font(PairingStyle.stageIconFont)
            .foregroundStyle(MessagesStyle.secondary)
          Text("Allow camera access to scan the orb, or type the code below.")
            .font(MessagesStyle.caption)
            .foregroundStyle(MessagesStyle.secondary)
            .multilineTextAlignment(.center)
          #if os(iOS)
            Button("Open Settings") {
              if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
              }
            }
            .font(MessagesStyle.caption.weight(.semibold))
            .foregroundStyle(NessaColor.accentInk)
            .buttonStyle(.nessaPress)
          #endif
        }
        .padding(NessaSpacing.lg)
      }
    }
    .frame(width: PairingStyle.window, height: PairingStyle.window)
    .overlay {
      shape.strokeBorder(NessaColor.hairline, lineWidth: PairingStyle.windowRim)
    }
    .overlay {
      NessaPairingReticle(scanning: isActivelyScanning, spotted: orbSpotted)
    }
    .accessibilityLabel(isActivelyScanning ? "Orb scanner camera" : "Camera")
  }

  private func stage(
    icon: String, title: String, detail: String?, step: (current: Int, total: Int)
  ) -> some View {
    NessaConnectionStageCard(
      icon: icon,
      title: title,
      detail: detail,
      tone: .active,
      step: step
    ) {
      PairingSecondaryButton("Cancel") { store.reset() }
    }
  }

  /// The Mac took the introduction: its owner compares this phone's key
  /// fingerprint with the one the Mac shows, then allows it there.
  private func confirming(_ gateway: FoundGateway, fingerprint: String?) -> some View {
    NessaConnectionStageCard(
      icon: "checkmark.shield",
      title: "Approve on \(gateway.name)",
      detail: "On your Mac, click Allow to finish connecting this phone.",
      step: (current: 2, total: 3)
    ) {
      if let fingerprint {
        VStack(spacing: NessaSpacing.xxs) {
          Text("Check this matches on your Mac")
            .font(MessagesStyle.caption)
            .foregroundStyle(MessagesStyle.secondary)
          Text(fingerprint)
            .font(PairingStyle.fingerprintFont)
            .foregroundStyle(MessagesStyle.foreground)
            .speechSpellsOutCharacters()
            .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
      }
      PairingSecondaryButton("Cancel") { store.reset() }
    }
  }

  private func choosing(_ found: [FoundGateway]) -> some View {
    VStack(alignment: .leading, spacing: NessaSpacing.sm) {
      VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
        Text("Which Mac?").font(MessagesStyle.title)
        Text("Select the Mac showing the pairing orb.")
          .font(MessagesStyle.caption)
          .foregroundStyle(MessagesStyle.secondary)
      }
      PairingChoiceList(
        choices: found.map { PairingChoice(id: $0.id, title: $0.name, detail: nil) }
      ) { choice in
        if let gateway = found.first(where: { $0.id == choice.id }) { store.choose(gateway) }
      }

      PairingSecondaryButton("Cancel") { store.reset() }
        .frame(maxWidth: .infinity)
        .padding(.top, NessaSpacing.xs)
    }
  }

  private func linked(_ desktop: LinkedDesktop) -> some View {
    NessaConnectionStageCard(
      icon: "checkmark",
      title: "Paired with \(desktop.name)",
      detail: "Your phone is connected. Chats and projects from your Mac appear here.",
      tone: .success
    ) {
      Button { dismiss() } label: {
        Text("Done").frame(maxWidth: .infinity)
      }
      .buttonStyle(.nessaPrimary)
    }
  }

  private func submitTyped() {
    guard OrbCode.parse(typed) != nil else { return }
    store.submit(code: typed)
  }

  private func startCamera() async {
    #if os(iOS)
      let availability = await CameraOrbReader.availability()
      // Closed while the camera prompt was up: nothing is left to stop it.
      guard !Task.isCancelled else { return }
      switch availability {
      case .ready:
        camera = .ready
        if phaseKey == "idle" { start() }
      default:
        camera = .denied
      }
    #else
      camera = .denied
    #endif
  }

  #if os(iOS)
    private func start() {
      reader.start(
        onSpotted: {
          Task { @MainActor in
            guard !store.busy else { return }
            orbSpotted = true
            spottedClearTask?.cancel()
            spottedClearTask = Task {
              try? await Task.sleep(for: .milliseconds(700))
              if !Task.isCancelled { orbSpotted = false }
            }
          }
        },
        onCode: { code in
          Task { @MainActor in
            guard !store.busy else { return }
            typed = code
            orbSpotted = false
            codeReads &+= 1
            store.submit(code: code)
          }
        })
    }
  #endif
}

#if os(iOS)
  /// The camera's live picture, filling its window.
  private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    func makeUIView(context: Context) -> PreviewView {
      let view = PreviewView()
      view.preview.session = session
      view.preview.videoGravity = .resizeAspectFill
      return view
    }
    func updateUIView(_ view: PreviewView, context: Context) {}
    final class PreviewView: UIView {
      override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
      var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
  }
#endif
