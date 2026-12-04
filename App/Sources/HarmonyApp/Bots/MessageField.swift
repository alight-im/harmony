import AlightUIOutsiderUI
import Foundation
import HarmonyClient
import HarmonyCore
import SwiftUI

/// The regular draft stays intact while the person composes a focused reply.
struct MessageField: View {
  let model: ConversationModel
  let name: String
  let reply: ChatMessage?
  var active = true
  var sent: (() -> Void)? = nil
  @Environment(AppModel.self) private var app
  @Environment(\.showBanner) private var banner
  @Environment(\.scenePhase) private var scenePhase
  @FocusState.Binding var focused: Bool
  @State private var draft = ""
  @State private var loaded = false
  @State private var attachments = ComposerAttachments()
  @State private var sending = false
  @State private var stopping = false
  @State private var bounds: CGRect?
  #if os(iOS)
    @State private var dictation = ComposerDictation()
    @State private var listening = false
  #endif

  private var key: String {
    guard let reply else { return model.id }
    return "reply.\(model.id.utf8.count).\(model.id).\(reply.id)"
  }

  private var hasContent: Bool {
    !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty
  }

  var body: some View {
    VStack(spacing: 0) {
      if !attachments.isEmpty {
        ComposerAttachmentStripView(attachments: attachments)
          .padding([.horizontal, .top], 10)
      }
      HStack(alignment: .bottom, spacing: 0) {
        ComposerAddButton(attachments: attachments, composerFrame: bounds)
        TextField(placeholder, text: $draft, axis: .vertical)
          .textFieldStyle(.plain)
          .lineLimit(1...6)
          .font(.body)
          .focused($focused)
          .multilineTextAlignment(draft.isEmpty && !focused ? .center : .leading)
          .frame(minHeight: 44)
          .submitLabel(.send)
          .onSubmit { if canSubmit { sending = true } }
        controls
      }
      .buttonStyle(.plain)
    }
    .disabled(sending)
    .alightSurface(.glass(interactive: true), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { bounds = $0 }
    .onAppear {
      if !loaded {
        draft = app.drafts.text(for: key)
        loaded = true
      }
    }
    .onChange(of: draft) { _, value in app.drafts.save(value, for: key) }
    .task(id: sending) {
      guard sending else { return }
      defer { sending = false }
      await submit()
    }
    .task(id: stopping) {
      guard stopping else { return }
      defer { stopping = false }
      await model.stop()
    }
    #if os(iOS)
      .task(id: listening) {
        if listening {
          dictation.failure = nil
          await dictation.start(after: draft) { value in
            if listening { draft = value }
          }
          if Task.isCancelled || !listening { dictation.stop() }
          if !dictation.isListening { listening = false }
        } else { dictation.stop() }
      }
      .onChange(of: dictation.isListening) { _, active in if !active { listening = false } }
      .onChange(of: active) { _, visible in if !visible { stopListening() } }
      .onChange(of: scenePhase) { _, phase in if phase == .background { stopListening() } }
      .onDisappear { stopListening() }
      .errorBanner(dictation.failure)
    #endif
  }

  private var placeholder: String { reply == nil ? "Message \(name)" : "Reply" }
  private var canSubmit: Bool {
    hasContent && attachments.isReady && !sending && !stopping &&
      (!model.isReplying || (reply == nil && attachments.isEmpty))
  }

  @ViewBuilder private var controls: some View {
    #if os(iOS)
      if listening || (!hasContent && !model.isReplying) {
        Button { listening.toggle() } label: {
          Image(systemName: listening ? "waveform.circle.fill" : "mic")
            .font(.title3.weight(.medium)).frame(width: 44, height: 44)
        }
        .accessibilityLabel(listening ? "Stop dictation" : "Dictate message")
      }
    #endif
    if sending {
      ProgressView().frame(width: 44, height: 44)
    } else if model.isReplying && !canSubmit {
      Button { stopping = true } label: {
        Image(systemName: "stop.circle.fill").font(.title2).frame(width: 44, height: 44)
      }.accessibilityLabel("Stop reply").disabled(stopping)
    } else if hasContent || !Platform.isTouchDevice {
      Button { sending = true } label: {
        Image(systemName: "arrow.up.circle.fill").font(.title).foregroundStyle(.blue)
          .frame(width: 44, height: 44)
      }.disabled(!canSubmit).accessibilityLabel("Send message")
    }
  }

  private func stopListening() {
    #if os(iOS)
      listening = false
      dictation.stop()
    #endif
  }

  private func submit() async {
    stopListening()
    do {
      guard attachments.isReady, hasContent else { return }
      let files = try await ComposerAttachments.records(for: attachments.itemsForSending, through: app.files)
      try Task.checkCancellation()
      let accepted: Bool
      if model.isReplying && reply == nil && files.isEmpty {
        accepted = await model.steer(draft)
      } else {
        accepted = await model.send(draft, attachments: files, replyingTo: reply?.id)
      }
      guard accepted else { return }
      app.drafts.save("", for: key)
      draft = ""
      attachments.removeAll()
      sent?()
    } catch is CancellationError {
      return
    } catch {
      banner(.error("Couldn’t send the attachment. \(error)"))
    }
  }
}
