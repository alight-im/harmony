#if os(iOS)
  import AlightUIOutsiderUI
  import AVFoundation
  import Foundation
  import HarmonyClient
  import HarmonyCore
  import SwiftUI

  /// A voice session uses the same durable conversation as the keyboard.
  /// Only a confirmed utterance is submitted. The recognizer stays off during playback.
  struct VoiceConversation: View {
    let model: ConversationModel
    let name: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var input = ComposerDictation()
    @State private var output = AVSpeechSynthesizer()
    @State private var words = ""
    @State private var previous: String?
    @State private var pending = false
    @State private var recording = false
    @State private var submitting = false
    @State private var failure: String?

    var body: some View {
      VStack(spacing: 26) {
        Spacer()
        Face().frame(width: 116, height: 116)
        Text(name).font(.title.bold())
        Text(status).font(.headline).foregroundStyle(.secondary)
        ScrollView {
          Text(words.isEmpty ? (model.messages.last?.text ?? "") : words)
            .font(.title3).multilineTextAlignment(.center).textSelection(.enabled)
        }
        .defaultScrollAnchor(.bottom)
        HStack(spacing: 24) {
          Button {
            if recording {
              recording = false
              input.stop()
            } else {
              output.stopSpeaking(at: .immediate)
              recording = true
            }
          } label: {
            Image(systemName: recording ? "stop.fill" : "mic.fill")
              .frame(width: 62, height: 62).alightSurface(.glass, in: Circle())
          }
          .accessibilityLabel(recording ? "Stop listening" : "Speak")
          .disabled(model.isReplying || submitting)
          if !words.isEmpty {
            Button { submitting = true } label: {
              Image(systemName: "arrow.up").frame(width: 62, height: 62)
                .foregroundStyle(Color.alightOnPrimary).background(Color.alightPrimaryFill, in: Circle())
            }
            .accessibilityLabel("Send")
            .disabled(model.isReplying || submitting)
          }
          Button { dismiss() } label: {
            Image(systemName: "phone.down.fill").frame(width: 62, height: 62)
              .foregroundStyle(.white).background(.red, in: Circle())
          }.accessibilityLabel("End voice conversation")
        }
        .font(.title2).buttonStyle(.plain)
      }
      .padding(32)
      .errorBanner(failure ?? input.failure ?? model.replyFailure)
      .task(id: recording) {
        guard recording else { return }
        input.failure = nil
        await input.start(after: words) { text in if recording { words = text } }
        if Task.isCancelled || !recording { input.stop() }
        if !input.isListening { recording = false }
      }
      .onChange(of: input.isListening) { _, listening in if !listening { recording = false } }
      .task(id: submitting) {
        guard submitting else { return }
        defer { submitting = false }
        recording = false
        input.stop()
        previous = model.messages.last?.id
        if await model.send(words) {
          words = ""
          pending = true
          speakIfReady()
        } else {
          failure = model.failure.map { String(describing: $0) }
        }
      }
      .onChange(of: model.messages.last?.record.state) { _, _ in speakIfReady() }
      .onChange(of: model.isReplying) { _, _ in speakIfReady() }
      .onChange(of: phase) { _, value in if value == .background { end() } }
      .onDisappear { end() }
    }

    private var status: String {
      if input.isListening { return "Listening" }
      if model.isReplying || submitting { return "Thinking" }
      return words.isEmpty ? "Tap the microphone to speak" : "Send when ready"
    }

    private func speakIfReady() {
      guard pending, let turn = model.messages.last, turn.id != previous,
            turn.role == .assistant, turn.record.state == .sent else { return }
      pending = false
      do {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .spokenAudio, options: [])
        output.speak(AVSpeechUtterance(string: turn.text))
      } catch {
        failure = "Couldn’t play the reply. \(explain(error))"
      }
    }

    private func end() {
      pending = false
      recording = false
      input.stop()
      output.stopSpeaking(at: .immediate)
    }
  }
#endif
