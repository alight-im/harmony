#if os(iOS)
  import AVFoundation
  import SwiftUI
  import UIKit

  /// The live picture of a ``CameraSession``.
  struct CameraPreview: UIViewRepresentable {
    let camera: CameraSession

    func makeUIView(context: Context) -> CameraPreviewView {
      let view = CameraPreviewView()
      view.backgroundColor = .black
      view.previewLayer.session = camera.session
      view.previewLayer.videoGravity = .resizeAspectFill
      return view
    }

    func updateUIView(_ view: CameraPreviewView, context: Context) {}
  }
#endif
