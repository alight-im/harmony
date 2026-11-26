#if os(iOS)
  import AVFoundation

  /// Receives one photo from `AVCapturePhotoOutput`, whose delegate protocol
  /// is the only way it reports, and hands the bytes to the waiting capture.
  final class PhotoCaptureProcessor: NSObject, AVCapturePhotoCaptureDelegate, Sendable {
    private let continuation: CheckedContinuation<Data?, Never>

    init(continuation: CheckedContinuation<Data?, Never>) {
      self.continuation = continuation
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: (any Error)?) {
      continuation.resume(returning: error == nil ? photo.fileDataRepresentation() : nil)
    }
  }
#endif
