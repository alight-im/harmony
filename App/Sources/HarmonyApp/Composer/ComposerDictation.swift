#if os(iOS)
  import AVFoundation
  import Observation
  import Speech

  /// The composer's microphone: dictation into the field with the system's
  /// speech recognizer, on the device where it can. What is heard so far
  /// goes into the draft as it comes; tapping again stops.
  @MainActor
  @Observable
  final class ComposerDictation {
    private(set) var isListening = false
    /// Why dictation could not start or stopped, for a banner.
    var failure: String?

    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var sink: RecognitionSink?
    /// The draft as it was when listening began; the words heard go after it.
    @ObservationIgnored private var base = ""

    /// Starts listening, putting what is heard after `draft` through `update`.
    func start(after draft: String, update: @escaping @MainActor @Sendable (String) -> Void) async {
      guard !isListening else { return }
      guard await Self.authorized() else {
        failure = "Dictation needs access to the microphone and speech recognition. Allow both in Settings."
        return
      }
      guard let recognizer = SFSpeechRecognizer(), recognizer.isAvailable else {
        failure = "Speech recognition isn't available right now."
        return
      }
      do {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: .duckOthers)
        try session.setActive(true, options: .notifyOthersOnDeactivation)

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        let sink = RecognitionSink(request: request)
        let input = engine.inputNode
        Self.installTap(on: input, sink: sink)
        engine.prepare()
        try engine.start()

        base = draft
        self.sink = sink
        isListening = true
        task = Self.recognitionTask(recognizer, request: request, owner: self, update: update)
      } catch {
        failure = "Couldn't start dictation: \(error.localizedDescription)"
        stop()
      }
    }

    /// Audio and speech callbacks arrive on system queues, not the main actor.
    nonisolated private static func installTap(on input: AVAudioInputNode, sink: RecognitionSink) {
      input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in
        sink.append(buffer)
      }
    }

    nonisolated private static func recognitionTask(
      _ recognizer: SFSpeechRecognizer,
      request: SFSpeechAudioBufferRecognitionRequest,
      owner: ComposerDictation,
      update: @escaping @MainActor @Sendable (String) -> Void
    ) -> SFSpeechRecognitionTask {
      recognizer.recognitionTask(with: request) { [weak owner] result, error in
        // Only Sendable values cross to the main actor.
        let heard = result?.bestTranscription.formattedString
        let isFinal = result?.isFinal ?? false
        let failed = error.map { ($0 as NSError).code != 216 && ($0 as NSError).code != 301 } ?? false
        let message = error?.localizedDescription
        let ended = isFinal || error != nil
        Task { @MainActor [weak owner] in
          guard let owner else { return }
          if let heard { update(owner.joined(heard)) }
          if failed, let message { owner.failure = "Dictation stopped: \(message)" }
          if ended { owner.stop() }
        }
      }
    }

    /// Stops listening; what was heard stays in the draft.
    func stop() {
      guard isListening || engine.isRunning else { return }
      if engine.isRunning {
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
      }
      sink?.end()
      task?.finish()
      task = nil
      sink = nil
      isListening = false
      do {
        try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
      } catch {
        failure = "Couldn't give the microphone back: \(error.localizedDescription)"
      }
    }

    /// The draft as it was with `heard` after it, a space between.
    private func joined(_ heard: String) -> String {
      guard !base.isEmpty else { return heard }
      return base.last?.isWhitespace == true ? base + heard : base + " " + heard
    }

    /// The speech authorization callback runs on a system queue, not the main actor.
    nonisolated private static func authorized() async -> Bool {
      let speech = await withCheckedContinuation { continuation in
        SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
      }
      guard speech == .authorized else { return false }
      return await AVAudioApplication.requestRecordPermission()
    }
  }

  /// Hands the microphone's buffers to the recognition request from the
  /// audio thread, where AVAudioEngine's tap runs. The request is made for
  /// this (Apple's documented use) but is not marked Sendable.
  private final class RecognitionSink: @unchecked Sendable {
    private let request: SFSpeechAudioBufferRecognitionRequest

    init(request: SFSpeechAudioBufferRecognitionRequest) { self.request = request }

    func append(_ buffer: AVAudioPCMBuffer) { request.append(buffer) }
    func end() { request.endAudio() }
  }
#endif
