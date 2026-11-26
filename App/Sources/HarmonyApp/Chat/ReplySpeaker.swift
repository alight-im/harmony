import AVFoundation
import Observation

/// Reads a reply aloud with the system's speech voice, one reply at a time:
/// starting another stops the one being read.
@MainActor
@Observable
final class ReplySpeaker {
  static let shared = ReplySpeaker()

  /// The message being read, if any.
  private(set) var speaking: String?

  private let synthesizer = AVSpeechSynthesizer()
  private let delegate = Delegate()

  private init() {
    synthesizer.delegate = delegate
    delegate.finished = { [weak self] in self?.speaking = nil }
  }

  /// Reads `text` for `message`, or stops when that message is the one
  /// being read.
  func toggle(_ message: String, text: String) {
    if speaking == message {
      synthesizer.stopSpeaking(at: .immediate)
      speaking = nil
      return
    }
    synthesizer.stopSpeaking(at: .immediate)
    speaking = message
    synthesizer.speak(AVSpeechUtterance(string: text))
  }

  /// Hears when an utterance ends; the synthesizer's delegate is the only
  /// way it says so.
  private final class Delegate: NSObject, AVSpeechSynthesizerDelegate {
    @MainActor var finished: () -> Void = {}

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
      Task { @MainActor in self.finished() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
      Task { @MainActor in self.finished() }
    }
  }
}
