import AlightUIOutsiderUI
import HarmonyClient
import HarmonyCore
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
  /// Whether the new Work chat's controls show only while the person is
  /// composing (the editor has the keyboard, or holds text): the Work list's
  /// composer, which is a list's composer until it is used.
  var workControlsWhileComposing = false
  /// Bumped to put the keyboard in the editor, such as a "New chat" asking
  /// for the Work list's composer.
  var focusRequests = 0
  /// Called when the person sends, so the list can pin the new turn.
  var onSend: () -> Void = {}
  /// Called once the server has taken a message, so a screen holding a new
  /// conversation's composer can move on to the conversation.
  var onAccepted: () -> Void = {}
  /// Called whenever the composer opens or closes (``ComposerOpenReader``).
  var onComposingChange: (Bool) -> Void = { _ in }
  /// The field's placeholder; a new conversation asks openly, an existing
  /// one invites the next message.
  var placeholder: String?
  /// A permanent thread has its own draft even before the first send.
  var bot: ThreadControls?
  private var permanentThread: Bool { bot != nil }
  private var replyingTo: String? { bot?.reply?.id }
  @State private var suspended: [String: (attachments: ComposerAttachments, mentions: [Plugin])] = [:]

  @State private var text = ""
  @State private var editorProxy = ComposerEditorProxy()
  /// The message being sent; `.task(id:)` below runs the send for it.
  @State private var sending: OutgoingMessage?
  @State private var attachments = ComposerAttachments()
  /// The Apps mentioned with `@` in the message being written.
  @State private var mentions: [Plugin] = []
  /// Whether a drag of files or images is over the composer.
  @State private var isDropTargeted = false
  /// Counts stop requests; `.task(id:)` below runs each one.
  @State private var stopRequests = 0
  @State private var replyRequest: ReplyFailureRequests?
  @Environment(SendFlight.self) private var flight: SendFlight?
  @Environment(\.showBanner) private var showBanner
  @Environment(DeviceSettings.self) private var settings

  private var canSend: Bool {
    sending == nil && replyRequest == nil && bot?.enabled != false
      && ComposerRules.canSend(
        draft: AppMention.message(text, mentioning: mentions), isReplying: model.isReplying,
        hasAttachments: !attachments.isEmpty, replyingTo: replyingTo)
      // Files upload as they are added; the message waits for all of them.
      && attachments.isReady
  }

  var body: some View {
    #if os(iOS) && !targetEnvironment(macCatalyst)
      // The dock hosts the composer in UIKit, which does not pass the environment on.
      KeyboardDock(
        link: dock,
        metrics: composerMetrics,
        content: composerWithWorkContext.environment(app).environment(flight).environment(\.showBanner, showBanner).environment(settings)
          .environment(composerMetrics)
      )
      .ignoresSafeArea()
      .modifier(sendTasks)
      .onAppear(perform: takeDraft)
      .onChange(of: sending != nil) { _, busy in bot?.sending = busy }
      .onChange(of: replyingTo) { _, target in
        if target != nil { editorProxy.focus() } else { editorProxy.blur() }
      }
      .onChange(of: focusRequests) { editorProxy.focus() }
      .task(id: editorProxy.isFocused) { await followFocus() }
      .onChange(of: text) { app.drafts.save(text, for: draftKey) }
      .onChange(of: draftKey) { old, new in moveDraft(from: old, to: new) }
    #else
      composerWithWorkContext
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .modifier(sendTasks)
        .onAppear(perform: takeDraft)
      .onChange(of: sending != nil) { _, busy in bot?.sending = busy }
      .onChange(of: replyingTo) { _, target in
        if target != nil { editorProxy.focus() } else { editorProxy.blur() }
      }
        .onChange(of: text) { app.drafts.save(text, for: draftKey) }
        .onChange(of: draftKey) { old, new in moveDraft(from: old, to: new) }
    #endif
  }

  /// Where this composer's draft is kept: the conversation's own id once it
  /// exists; before that, the new-chat screen of its kind (and project), so
  /// a draft started there is still there on the next visit, which mints a
  /// fresh id.
  private var draftKey: String {
    if permanentThread {
      return ComposerRules.draftKey(conversation: model.id, replyingTo: replyingTo)
    }
    guard model.conversation == nil else { return model.id }
    return "new.\(model.newKind.rawValue).\(model.project ?? "none")"
  }

  /// Switches drafts when the key changes under the composer: the text
  /// stays saved under the old key and the new key's draft shows. The
  /// new-chat screen switching between Chat and Work keeps one draft for
  /// each; a new conversation becoming real on send has an empty field by
  /// then, which clears the new-chat draft.
  private func moveDraft(from old: String, to new: String) {
    if permanentThread {
      if !attachments.isEmpty || !mentions.isEmpty { suspended[old] = (attachments, mentions) }
      let next = suspended.removeValue(forKey: new)
      attachments = next?.attachments ?? ComposerAttachments()
      mentions = next?.mentions ?? []
    }
    app.drafts.save(text, for: old)
    text = app.drafts.text(for: new)
  }

  /// The pictures being sent, each from its thumbnail in the composer, to
  /// fly into the message with the text.
  private var flyingImages: [SendFlightImage] {
    attachments.items.compactMap { item in
      guard item.isImage, !item.data.isEmpty, let start = AttachmentLanding.shared.frames[item.id],
        let image = SendFlightImage.thumbnail(from: item.data)
      else { return nil }
      return SendFlightImage(id: item.id, image: image, start: start)
    }
  }

  /// How far the bar sits in from the screen's sides: in further at rest,
  /// out to the screen while composing (``ComposerBar/restingSideInset``).
  private func sideInset(open: Bool) -> CGFloat {
    guard !Platform.isMac else { return 0 }
    return open ? ComposerBar.composingSideInset : ComposerBar.restingSideInset
  }

  /// Opens the bar once the keyboard has carried it up; closes it as soon as
  /// the field lets the keyboard go.
  private func followFocus() async {
    guard editorProxy.isFocused else {
      editorProxy.setOpen(false)
      return
    }
    do {
      try await Task.sleep(for: ComposerBar.openDelay)
    } catch is CancellationError {
      // Focus changed again before the bar opened: the next run decides.
      return
    } catch {
      showBanner(.error("Composer focus wait failed: \(explain(error))"))
      return
    }
    #if os(iOS) && DEBUG
      FrameTimingLog.shared.mark("open")
    #endif
    editorProxy.setOpen(true)
  }

  /// Starts with the conversation's draft, or the text "Try in chat" left
  /// for the next new chat, which the composer takes once.
  private func takeDraft() {
    if text.isEmpty { text = app.drafts.text(for: draftKey) }
    guard !permanentThread else { return }
    if !app.pendingAttachments.isEmpty {
      attachments.add(app.pendingAttachments)
      app.pendingAttachments = []
    }
    guard let draft = app.pendingDraft else { return }
    app.pendingDraft = nil
    if text.isEmpty { text = draft }
  }

  /// Keeps the desktop Work controls outside the attachment menu.
  private var composerWithWorkContext: some View {
    ComposerOpenReader(proxy: editorProxy, holdsOpen: !text.isEmpty || !attachments.isEmpty) { open in
      composerStack(open: open)
        .onChange(of: open, initial: true) { _, open in onComposingChange(open) }
    }
  }

  private func composerStack(open: Bool) -> some View {
    VStack(spacing: 0) {
      // Apps matching an `@` being typed take the Work controls' place, and
      // show over any composer that has none.
      if !mentionMatches.isEmpty {
        AppMentionSuggestions(apps: mentionMatches, onPick: mention)
          .readableColumn()
          .padding(.horizontal, sideInset(open: open))
          .padding(.bottom, 8)
          .transition(.move(edge: .bottom).combined(with: .opacity))
      // Above the new-chat composer on every device, iPhone included
      // (docs/DATA.md, Where a conversation works).
      } else if !permanentThread, model.conversation == nil, model.project == nil, !workControlsWhileComposing || open {
        WorkContextBar()
          .readableColumn()
          .padding(.bottom, 14)
          .transition(.move(edge: .bottom).combined(with: .opacity))
      }
      if let bot, !bot.enabled, sending == nil {
        if bot.isProfile || bot.task != nil {
          Button(bot.isProfile ? "Edit Paused Bot" : "Edit Paused Task") { bot.edit() }
            .buttonStyle(.bordered)
            .padding(.vertical, 8)
        } else if bot.failure == nil {
          ProgressView().padding()
        }
      } else {
        composer(open: open)
      }
    }
    // The Work list's controls come in and go as composing starts and ends.
    .animation(ComposerBar.morph, value: open)
    .animation(.snappy(duration: 0.2), value: mentionMatches.map(\.id))
  }

  private func composer(open: Bool) -> some View {
    ComposerBar(
      model: model, text: $text, editorProxy: editorProxy, canSend: canSend,
      onSend: { submit() }, onSendAtNextStep: { submit(steering: .nextStep) }, onStop: { stopRequests += 1 },
      notice: notice, onDismissNotice: dismissNotice,
      onRetryNotice: retryAction,
      placeholder: placeholder ?? "Ask Harmony",
      attachments: attachments,
      mentions: mentions, onRemoveMention: { app in mentions.removeAll { $0.id == app.id } },
      isExpanded: open, replyingTo: replyingTo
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
    .padding(.horizontal, sideInset(open: open))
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
          .padding(.horizontal, sideInset(open: open))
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
        showBanner(.error("Attaching failed: \(explain(error))"))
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
    guard replyRequest == nil, model.failure == nil, model.replyFailure != nil,
          model.unsent != nil || model.messages.contains(where: { $0.role == .user }) else { return nil }
    return { retryNotice() }
  }

  /// Retry always acts on the failed turn. New text and uploads belong to the draft.
  private func retryNotice() {
    guard !model.isReplying, sending == nil else { return }
    let choice = ModelChoice(conversation: model, app: app)
    replyRequest = .retry(choice.selection.route, choice.effectiveThinking)
  }

  private func dismissNotice() {
    if model.failure != nil {
      model.dismissFailure()
    } else {
      if replyRequest == nil { replyRequest = .dismiss }
    }
  }

  private var sendTasks: SendTasks {
    SendTasks(
      model: model, text: $text, sending: $sending, attachments: attachments, files: app.files, showBanner: showBanner,
      stopRequests: stopRequests, replyRequest: $replyRequest, onAccepted: onAccepted)
  }

  /// Sends the composer's message: a new turn, or, while a reply runs, into
  /// it, at once unless `steering` says otherwise (docs/DATA.md, Steering).
  private func submit(steering: OutgoingMessage.Steering = .now) {
    guard canSend else { return }
    let outgoing = ComposerRules.outgoing(AppMention.message(text, mentioning: mentions))
    if ComposerRules.steers(isReplying: model.isReplying) {
      sending = OutgoingMessage(text: outgoing, attachments: [], steering: steering)
      text = ""
      mentions = []
      return
    }
    ModelChoice(conversation: model, app: app).pinSelection()
    flight?.launch(
      outgoing, images: flyingImages, known: Set(model.messages.map(\.id)), messages: model.messages,
      padding: settings.messageDensity.bubblePadding)
    sending = OutgoingMessage(text: outgoing, attachments: attachments.itemsForSending, replyingTo: replyingTo)
    onSend()
    // The message shows in the conversation at once; clear the field now and
    // put the text and files back if the server refuses it.
    text = ""
    mentions = []
    attachments.removeAll()
  }

  /// The installed Apps matching the `@` word being typed; empty when none
  /// is being typed.
  private var mentionMatches: [Plugin] {
    guard let query = AppMention.query(in: text) else { return [] }
    return AppMention.matches(query, in: app.apps.installedPlugins, excluding: mentions)
  }

  /// Turns the `@` word being typed into `plugin`'s chip.
  private func mention(_ plugin: Plugin) {
    text = AppMention.removingQuery(from: text)
    mentions.append(plugin)
  }
}

/// Runs the composer's sends and stops from `.task(id:)`, so no task is stored.
private struct SendTasks: ViewModifier {
  let model: ConversationModel
  @Binding var text: String
  @Binding var sending: OutgoingMessage?
  let attachments: ComposerAttachments
  let files: FileTransfer?
  let showBanner: ShowBannerAction
  let stopRequests: Int
  @Binding var replyRequest: ReplyFailureRequests?
  let onAccepted: () -> Void

  func body(content: Content) -> some View {
    content
      .task(id: sending) {
        guard let outgoing = sending else { return }
        if let steering = outgoing.steering {
          let taken = await model.steer(outgoing.text, interrupts: steering == .now)
          guard !Task.isCancelled else { return }
          // `model.failure` says why; the text goes back to be sent again.
          if !taken, text.isEmpty { text = outgoing.text }
          sending = nil
          return
        }
        let uploaded: [AttachmentRecord]
        do {
          uploaded = try await ComposerAttachments.records(for: outgoing.attachments, through: files)
        } catch {
          guard !Task.isCancelled else { return }
          showBanner(.error("Couldn't upload the files: \(explain(error))"))
          if text.isEmpty { text = outgoing.text }
          attachments.restore(outgoing.attachments)
          sending = nil
          return
        }
        let accepted = await model.send(outgoing.text, attachments: uploaded, replyingTo: outgoing.replyingTo)
        guard !Task.isCancelled else { return }
        if accepted { onAccepted() }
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
      .task(id: replyRequest) {
        guard let request = replyRequest else { return }
        defer { replyRequest = nil }
        switch request {
        case .retry(let route, let effort):
          if await model.retryFailedReply(using: route, thinking: effort) { onAccepted() }
        case .dismiss:
          await model.dismissReplyFailure()
        }
      }
  }
}
