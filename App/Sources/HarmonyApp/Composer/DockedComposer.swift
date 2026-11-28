import HarmonyClient
import HarmonyCore
import HarmonyUI
import SwiftUI

/// The composer a conversation screen shows.
///
/// On iOS it docks above the keyboard: place it as an overlay that fills the
/// screen (`.overlay { DockedComposer(...) }`); touches outside the composer
/// reach the content underneath. On macOS it is an ordinary view for the
/// bottom of the column. Either way it keeps the draft, sends through
/// ``ConversationModel/send(_:attachments:)`` and reports its height.
struct DockedComposer: View {
  let model: ConversationModel
  @Environment(AppModel.self) private var app
  @Environment(DockedComposerMetrics.self) private var composerMetrics
  /// Where the composer's top edge is, for the message list above it.
  var dock: ComposerDockLink
  /// Called when the person sends, so the list can pin the new turn.
  var onSend: () -> Void = {}

  @State private var text = ""
  @State private var editorProxy = ComposerEditorProxy()
  /// The message being sent; `.task(id:)` below runs the send for it.
  @State private var sending: OutgoingMessage?
  @State private var attachments = ComposerAttachments()
  /// Whether a drag of files or images is over the composer.
  @State private var isDropTargeted = false
  /// Counts stop requests; `.task(id:)` below runs each one.
  @State private var stopRequests = 0
  @State private var replyRequests = ReplyFailureRequests()
  @Environment(SendFlight.self) private var flight: SendFlight?
  @Environment(ToastCenter.self) private var toastCenter
  @Environment(DeviceSettings.self) private var settings

  private var canSend: Bool {
    sending == nil
      && ComposerRules.canSend(draft: text, isReplying: model.isReplying, hasAttachments: !attachments.isEmpty)
  }

  var body: some View {
    #if os(iOS) && !targetEnvironment(macCatalyst)
      // The dock hosts the composer in UIKit, which does not pass the environment on.
      KeyboardDock(
        link: dock,
        metrics: composerMetrics,
        content: composerWithWorkContext.environment(app).environment(flight).environment(toastCenter).environment(settings)
          .environment(composerMetrics)
      )
      .ignoresSafeArea()
      .modifier(sendTasks)
      .onAppear(perform: takeDraft)
      .onChange(of: text) { ComposerDrafts.save(text, for: model.id) }
      .onChange(of: model.unsent?.text, initial: true) { _, unsent in takeUnsent(unsent) }
    #else
      composerWithWorkContext
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .modifier(sendTasks)
        .onAppear(perform: takeDraft)
        .onChange(of: text) { ComposerDrafts.save(text, for: model.id) }
        .onChange(of: model.unsent?.text, initial: true) { _, unsent in takeUnsent(unsent) }
    #endif
  }

  /// Starts with the conversation's draft, or the text "Try in chat" left
  /// for the next new chat, which the composer takes once.
  private func takeDraft() {
    if text.isEmpty { text = ComposerDrafts.text(for: model.id) }
    if !app.pendingAttachments.isEmpty {
      attachments.add(app.pendingAttachments)
      app.pendingAttachments = []
    }
    guard let draft = app.pendingDraft else { return }
    app.pendingDraft = nil
    if text.isEmpty { text = draft }
  }

  /// The composer, with the Work bar (computer and folder) above it: on the
  /// new-chat screen it picks where the conversation works, and over an
  /// existing chat a folder pick switches it to Work (docs/DATA.md, Chats
  /// that switch to Work). Both composer layouts show the controls, and on
  /// iOS they move with the keyboard.
  private var composerWithWorkContext: some View {
    VStack(spacing: 0) {
      if model.conversation == nil, model.project == nil {
        WorkContextBar()
          .readableColumn()
          .padding(.bottom, 14)
      }
      if let conversation = model.conversation, conversation.kind == .chat, conversation.parent == nil {
        WorkContextBar(upgrading: model)
          .readableColumn()
          .padding(.bottom, 8)
      }
      if let conversation = model.conversation, conversation.kind == .work {
        RunningTasksLink(conversation: conversation.conversation, messages: model.messages)
          .readableColumn()
          .padding(.horizontal, Platform.isMac ? 4 : 24)
          .padding(.bottom, 8)
      }
      composer
    }
  }

  private var composer: some View {
    ComposerBar(
      model: model, text: $text, editorProxy: editorProxy, canSend: canSend,
      onSend: submit, onStop: { stopRequests += 1 },
      notice: notice, onDismissNotice: dismissNotice,
      onRetryNotice: retryAction, attachments: attachments
    )
    // Push the whole composer down to dismiss the keyboard; flick it up (while
    // unfocused) to bring it up. Runs alongside text selection and scrolling;
    // only a deliberate, vertical-dominant drag acts.
    .simultaneousGesture(
      DragGesture(minimumDistance: 24, coordinateSpace: .local)
        .onEnded { value in
          let dy = value.translation.height
          guard abs(dy) > abs(value.translation.width) * 1.5 else { return }
          if dy > 36 {
            editorProxy.blur()
          } else if dy < -36 {
            editorProxy.focus()
          }
        }
    )
    .readableColumn()
    .padding(.horizontal, Platform.isMac ? 0 : 12)
    // Images and files dropped on the composer attach, as in every app.
    .dropDestination(for: DroppedAttachmentFile.self) { files, _ in
      attach(files)
      return !files.isEmpty
    } isTargeted: { isDropTargeted = $0 }
    .overlay {
      if isDropTargeted {
        RoundedRectangle(cornerRadius: 28, style: .continuous)
          .strokeBorder(.tint, lineWidth: 2)
          .readableColumn()
          .padding(.horizontal, Platform.isMac ? 0 : 12)
          .allowsHitTesting(false)
      }
    }
  }

  /// Adds dropped files to the attachments, reading them off the main actor.
  private func attach(_ files: [DroppedAttachmentFile]) {
    Task {
      do {
        let dropped = try await AttachmentImports.attachments(from: files.map(\.url))
        attachments.add(dropped)
        for file in files { try file.discard() }
      } catch {
        toastCenter.show("Attaching failed: \(error.localizedDescription)")
      }
    }
  }

  /// A failed send on this device first, else the failed reply every
  /// device shows (`conversations.failure`).
  private var notice: String? {
    model.failure.map(ChatFailureText.text(for:)) ?? model.replyFailure
  }

  /// Retry on the notice: only for a failed reply, not a failed send here.
  private var retryAction: (() -> Void)? {
    guard model.failure == nil, model.replyFailure != nil else { return nil }
    return { retryNotice() }
  }

  /// A failed message goes again from the composer, where it was put back;
  /// a failed retry of a message that stayed is retried in place.
  private func retryNotice() {
    if model.unsent != nil {
      if text.isEmpty, let unsent = model.unsent?.text { text = unsent }
      submit()
    } else {
      replyRequests.retries += 1
    }
  }

  /// Puts the message whose reply failed back in the composer, on whichever
  /// device opens the conversation, unless the person is already typing.
  private func takeUnsent(_ unsent: String?) {
    guard let unsent, text.isEmpty else { return }
    text = unsent
  }

  private func dismissNotice() {
    if model.failure != nil {
      model.dismissFailure()
    } else {
      replyRequests.dismissals += 1
    }
  }

  private var sendTasks: SendTasks {
    SendTasks(
      model: model, text: $text, sending: $sending, attachments: attachments, files: app.files, toasts: toastCenter,
      stopRequests: stopRequests, replyRequests: replyRequests)
  }

  private func submit() {
    guard canSend else { return }
    ModelChoice(conversation: model, app: app).pinSelection()
    let outgoing = ComposerRules.outgoing(text)
    flight?.launch(
      outgoing, known: Set(model.messages.map(\.id)), messages: model.messages,
      padding: settings.messageDensity.bubblePadding)
    sending = OutgoingMessage(text: outgoing, attachments: attachments.items)
    onSend()
    // The message shows in the conversation at once; clear the field now and
    // put the text and files back if the server refuses it.
    text = ""
    attachments.removeAll()
  }
}

/// Runs the composer's sends and stops from `.task(id:)`, so no task is stored.
private struct SendTasks: ViewModifier {
  let model: ConversationModel
  @Binding var text: String
  @Binding var sending: OutgoingMessage?
  let attachments: ComposerAttachments
  let files: FileTransfer?
  let toasts: ToastCenter
  let stopRequests: Int
  let replyRequests: ReplyFailureRequests

  func body(content: Content) -> some View {
    content
      .task(id: sending) {
        guard let outgoing = sending else { return }
        let uploaded: [AttachmentRecord]
        do {
          uploaded = try await ComposerAttachments.records(for: outgoing.attachments, through: files)
        } catch {
          guard !Task.isCancelled else { return }
          toasts.show("Couldn't upload the files: \(error)")
          if text.isEmpty { text = outgoing.text }
          attachments.restore(outgoing.attachments)
          sending = nil
          return
        }
        let accepted = await model.send(outgoing.text, attachments: (model.unsent?.attachments ?? []) + uploaded)
        guard !Task.isCancelled else { return }
        if !accepted {
          // `model.failure` says why; the conversation screen shows it.
          if text.isEmpty { text = outgoing.text }
          attachments.restore(outgoing.attachments)
        }
        sending = nil
      }
      .task(id: stopRequests) {
        guard stopRequests > 0 else { return }
        await model.stop()
      }
      .task(id: replyRequests.retries) {
        guard replyRequests.retries > 0 else { return }
        await model.retryFailedReply()
      }
      .task(id: replyRequests.dismissals) {
        guard replyRequests.dismissals > 0 else { return }
        await model.dismissReplyFailure()
      }
  }
}
