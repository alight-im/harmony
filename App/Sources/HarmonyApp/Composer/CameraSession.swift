#if os(iOS)
  import AVFoundation
  import Logging

  /// Owns the capture session for the add menu's camera. AVFoundation wants
  /// session work on one serial queue off the main thread, so the actor runs
  /// on such a queue.
  actor CameraSession {
    static var isAvailable: Bool { AVCaptureDevice.default(for: .video) != nil }

    /// Read by the preview layer on the main actor. `AVCaptureSession` is not
    /// `Sendable`, but AVFoundation documents handing the session to a
    /// preview layer from any thread while it is configured on this queue.
    nonisolated(unsafe) let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private var input: AVCaptureDeviceInput?
    private var processor: PhotoCaptureProcessor?
    private let queue = DispatchSerialQueue(label: "harmony.camera")
    private static let logger = Logger(label: "harmony.camera")

    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    func start(position: AVCaptureDevice.Position) {
      session.beginConfiguration()
      session.sessionPreset = .photo
      if !session.outputs.contains(output), session.canAddOutput(output) { session.addOutput(output) }
      setInput(position)
      session.commitConfiguration()
      if !session.isRunning { session.startRunning() }
    }

    func use(_ position: AVCaptureDevice.Position) {
      session.beginConfiguration()
      setInput(position)
      session.commitConfiguration()
    }

    func stop() {
      if session.isRunning { session.stopRunning() }
    }

    /// Takes a photo and answers its bytes, or nil when none was taken.
    func capture(flash: Bool) async -> Data? {
      guard processor == nil, input != nil else { return nil }
      let settings = AVCapturePhotoSettings()
      if flash, output.supportedFlashModes.contains(.on) { settings.flashMode = .on }
      let data = await withCheckedContinuation { continuation in
        let processor = PhotoCaptureProcessor(continuation: continuation)
        self.processor = processor
        output.capturePhoto(with: settings, delegate: processor)
      }
      processor = nil
      return data
    }

    private func setInput(_ position: AVCaptureDevice.Position) {
      if let input { session.removeInput(input) }
      input = nil
      guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position)
      else { return }
      let next: AVCaptureDeviceInput
      do {
        next = try AVCaptureDeviceInput(device: device)
      } catch {
        Self.logger.error("could not open the camera", metadata: ["error": "\(error)"])
        return
      }
      guard session.canAddInput(next) else { return }
      session.addInput(next)
      input = next
    }
  }
#endif
