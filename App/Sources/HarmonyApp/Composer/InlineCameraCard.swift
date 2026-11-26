#if os(iOS)
  import AVFoundation
  import SwiftUI
  import UIKit

  /// The camera the add menu expands into: a live preview with a shutter,
  /// flash, flip, back to the menu, and close.
  struct InlineCameraCard: View {
    let onBack: () -> Void
    let onClose: () -> Void
    let onCapture: (Data) -> Void

    @State private var camera = CameraSession()
    @State private var position: AVCaptureDevice.Position = .back
    @State private var flashOn = false
    @State private var denied = false
    /// Counts shutter presses; `.task(id:)` below takes each photo.
    @State private var shots = 0
    @State private var capturing = false

    static let cornerRadius: CGFloat = 44

    var body: some View {
      ZStack {
        Color.black
        if denied {
          Text("Allow camera access in Settings to take photos.")
            .font(.callout)
            .foregroundStyle(.white.opacity(0.8))
            .multilineTextAlignment(.center)
            .padding(40)
        } else {
          CameraPreview(camera: camera)
        }
        controls
      }
      .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
      .task { await start() }
      .task(id: position) { if !denied { await camera.use(position) } }
      .task(id: shots) { await takePhoto() }
      .onDisappear { [camera] in Task { await camera.stop() } }
    }

    private var controls: some View {
      VStack(spacing: 14) {
        Spacer()
        HStack {
          Spacer()
          VStack(spacing: 14) {
            if position == .back {
              PanelRoundButton(symbol: flashOn ? "bolt.fill" : "bolt.slash.fill") { flashOn.toggle() }
            }
            PanelRoundButton(symbol: "arrow.triangle.2.circlepath") {
              position = position == .back ? .front : .back
            }
          }
        }
        HStack {
          PanelRoundButton(symbol: "chevron.left", action: onBack)
          Spacer()
          shutter
          Spacer()
          PanelRoundButton(symbol: "xmark", action: onClose)
        }
      }
      .padding(20)
    }

    private var shutter: some View {
      Button {
        Haptics.tap(.light)
        shots += 1
      } label: {
        Circle()
          .fill(.white)
          .frame(width: 64, height: 64)
          .padding(5)
          .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 4))
      }
      .buttonStyle(.plain)
      .disabled(denied || capturing)
      .accessibilityLabel("Take photo")
    }

    private func start() async {
      switch AVCaptureDevice.authorizationStatus(for: .video) {
      case .authorized:
        await camera.start(position: position)
      case .notDetermined:
        if await AVCaptureDevice.requestAccess(for: .video) {
          await camera.start(position: position)
        } else {
          denied = true
        }
      default:
        denied = true
      }
    }

    private func takePhoto() async {
      guard shots > 0, !capturing else { return }
      capturing = true
      let data = await camera.capture(flash: flashOn && position == .back)
      capturing = false
      if let data { onCapture(data) }
    }
  }
#endif
