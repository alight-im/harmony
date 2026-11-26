#if os(iOS)
  import AVFoundation
  import UIKit

  /// A view whose layer is a capture preview.
  final class CameraPreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

    var previewLayer: AVCaptureVideoPreviewLayer {
      // `layerClass` makes the layer this type.
      layer as! AVCaptureVideoPreviewLayer
    }
  }
#endif
