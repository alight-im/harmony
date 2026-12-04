import AlightUIOutsiderUI
import HarmonyCore
import HarmonyClient
import SwiftUI

/// The glass composer surface: text field and the plus, model and
/// send/stop row. It holds no state of its own; ``DockedComposer`` wires it.
///
/// Resting, it is one compact row (the plus, the field, the voice and send
/// buttons); once the person starts composing it grows into the field over
/// the full row (``ComposerBarLayout``).
struct ComposerBar: View {
  let model: ConversationModel
  @Binding var text: String
  var editorProxy: ComposerEditorProxy
  var canSend: Bool
  var onSend: () -> Void
  /// Sends into the running reply at its next step instead of at once
  /// (docs/DATA.md, Steering): the send button's menu while a reply runs.
  var onSendAtNextStep: () -> Void = {}
  var onStop: () -> Void
  /// A note above the field, such as why the last send failed.
  var notice: String?
  var onDismissNotice: () -> Void = {}
  /// Retries what the notice reports as failed; nil when there is nothing to retry.
  var onRetryNotice: (() -> Void)?
  var placeholder = "Ask Harmony"
  /// The files waiting to go with the message; nil where the composer takes none.
  var attachments: ComposerAttachments?
  /// The Apps mentioned in the message, shown as chips above the field.
  var mentions: [Plugin] = []
  /// Takes a mention out.
  var onRemoveMention: (Plugin) -> Void = { _ in }
  @Environment(SendFlight.self) private var flight: SendFlight?
  /// The glass's frame in the window, for the add menu to line up with.
  @State private var glassFrame: CGRect?
  #if os(iOS)
    @State private var dictation = ComposerDictation()
  #endif
  /// How wide the inline mentions are, which the text flows after.
  @State private var inlineMentionsWidth: CGFloat = 0

  /// Inside the glass, around everything, while composing.
  static let padding: CGFloat = 8
  /// The plus, model and send row's height while composing: its 44pt buttons.
  static let rowHeight: CGFloat = 44

  /// The height of one line of the field's text.
  private static var bodyLineHeight: CGFloat {
    #if os(iOS)
      UIFont.preferredFont(forTextStyle: .body).lineHeight
    #else
      NSFont.preferredFont(forTextStyle: .body).boundingRectForFont.height
    #endif
  }
  /// Inside the glass at rest: the compact bar, 48 points tall, that sits
  /// with the small tab bar as ChatGPT's does.
  static let restingPadding: CGFloat = 4
  /// The row's height at rest.
  static let restingRowHeight: CGFloat = 40
  /// From the resting composer's bottom edge to the middle of its row,
  /// where the sidebar lines up its buttons (the sidebar only opens over a
  /// resting composer).
  static let rowCenterFromBottom: CGFloat = restingPadding + restingRowHeight / 2

  /// The resting bar's corners: half its height (the row and the padding
  /// around it), so it is a true capsule.
  static let restingCornerRadius: CGFloat = restingPadding + restingRowHeight / 2
  /// How far the composer sits in from each side of the screen: narrower at
  /// rest, the screen's width while composing. Measured off ChatGPT's
  /// composer on a 428-point iPhone: 377 points wide at rest (25.5 a side),
  /// 403 points open (12.5 a side).
  static let restingSideInset: CGFloat = 25.5
  static let composingSideInset: CGFloat = 12.5
  /// The composing bar's corners.
  static let composingCornerRadius: CGFloat = 24

  /// The bar opening out into its composing shape and closing back: a
  /// critically damped spring that is done by about 250 ms, inside the
  /// keyboard's rise, so the bar never keeps growing after the keyboard has
  /// stopped (ChatGPT's is open by about 135 ms). It runs inside the
  /// keyboard dock's own view tree (``ComposerOpenReader``).
  static let morph = Animation.spring(response: 0.2, dampingFraction: 1)

  /// How long after the field takes the keyboard the bar opens out: it
  /// rides the keyboard up compact first and opens about two thirds of the
  /// way up (ChatGPT's opens 90 ms in), then rides the rest of the way
  /// open.
  static let openDelay: Duration = .milliseconds(60)

  /// Whether the composer the bar is in has settled into composing (the
  /// keyboard up, ``openDelay`` after focus); nil follows the field's focus
  /// directly, for a bar no dock drives.
  var isExpanded: Bool?
  var permanentThread = false
  var replyingTo: String?

  private var cornerRadius: CGFloat {
    isComposing ? Self.composingCornerRadius : Self.restingCornerRadius
  }

  /// Whether the bar takes its composing shape (the field on top, the
  /// model chip in the row): while the field has the keyboard, or there is
  /// text, a file or a notice in it. Resting, it is one compact row.
  /// The Mac keeps the composing shape: its field does not report focus,
  /// and the model chip must stay reachable before anything is typed.
  private var isComposing: Bool {
    Platform.isMac || (isExpanded ?? editorProxy.isFocused) || !text.isEmpty || !(attachments?.isEmpty ?? true)
      || notice != nil || !mentions.isEmpty
  }

  var body: some View {
    VStack(spacing: 0) {
      if let notice {
        ComposerNoticeBanner(text: notice, onRetry: onRetryNotice, onDismiss: onDismissNotice)
          .padding(.bottom, 6)
          .transition(.opacity)
      }
      if Platform.isMac, !mentions.isEmpty {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 6) {
            ForEach(mentions) { app in
              AppMentionChip(app: app) { onRemoveMention(app) }
            }
          }
        }
        .padding(.bottom, 6)
        .transition(.opacity)
      }
      if let attachments {
        ComposerAttachmentStripView(attachments: attachments)
          .padding(.bottom, attachments.isEmpty ? 0 : 8)
      }
      ComposerBarLayout(isComposing: isComposing, rowHeight: isComposing ? Self.rowHeight : Self.restingRowHeight) {
        ComposerTextView(
          text: $text, proxy: editorProxy, placeholder: placeholder,
          onSend: canSend ? onSend : nil,
          leadingWidth: Platform.isMac || mentions.isEmpty ? 0 : inlineMentionsWidth,
          onDeleteAtStart: mentions.last.map { last in { onRemoveMention(last) } }
        )
        // Mentioned Apps sit inline before the text, the text flowing after
        // them (ChatGPT's way), never a row of capsules above it.
        .overlay(alignment: .topLeading) {
          if !Platform.isMac, !mentions.isEmpty {
            HStack(spacing: 8) {
              ForEach(mentions) { app in
                AppMentionChip(app: app) { onRemoveMention(app) }
              }
            }
            .frame(height: ceil(Self.bodyLineHeight))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { inlineMentionsWidth = $0 }
            .padding(.top, 10)
            .padding(.leading, 6)
            .transition(.opacity)
          }
        }
        .onGeometryChange(for: CGRect.self) {
          $0.frame(in: .global)
        } action: { frame in
          flight?.source = frame
        }
        ComposerAddButton(attachments: attachments, composerFrame: glassFrame,
          showsWorkContext: !permanentThread && Platform.isTouchDevice && model.conversation == nil && model.project == nil)
        // Under the field while resting; it comes out with the row.
        ModelPickerChip(model: model, editor: editorProxy)
          .opacity(isComposing ? 1 : 0)
          .allowsHitTesting(isComposing)
          .animation(.easeOut(duration: 0.1), value: isComposing)
        HStack(spacing: 0) {
          // Only once a reply has measured the context: before that there
          // is nothing to show (a new chat, or one no reply has finished in).
          if isComposing, ContextIndicator.isAvailable(for: model.conversation) {
            ContextIndicator(conversation: model.conversation)
              .transition(.opacity)
          }
          // At rest the trailing control is the microphone alone, as the
          // reference composer has it. Once there is something to send (or
          // a reply to stop) it gives its place to send/stop with the same
          // 44-point frame, so the glass never jumps.
          ZStack {
            if ComposerRules.stops(isReplying: model.isReplying, draft: replyingTo == nil ? text : "") || canSend {
              actionButton
                .transition(.scale(scale: 0.72).combined(with: .opacity))
            } else {
              voiceButton
                .transition(.scale(scale: 0.72).combined(with: .opacity))
            }
          }
          .frame(width: 44, height: 44)
          .animation(.snappy(duration: 0.18), value: ComposerRules.stops(isReplying: model.isReplying, draft: replyingTo == nil ? text : "") || canSend)
        }
      }
    }
    .padding(isComposing ? Self.padding : Self.restingPadding)
    // The bar's empty glass, under its controls, focuses the editor.
    .alightSurface {
      Color.clear
        .contentShape(Rectangle())
        .onTapGesture { editorProxy.focus() }
    }
    .composerGlass(radius: cornerRadius, resting: !isComposing)
    // The glass's frame, which the add menu lines up with.
    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { glassFrame = $0 }
    // The change of shape rides the keyboard's own spring, so the bar grows
    // as the keyboard rises and settles with it.
    .animation(Self.morph, value: isComposing)
    // After the glass so the composer grows with the banner instead of
    // jumping first and letting the banner catch up.
    .animation(.snappy(duration: 0.25), value: notice)
  }

  /// Dictation into the field (``ComposerDictation``): the microphone in
  /// the field's color, a live waveform while it listens. The Mac has no
  /// dictation here yet, so its microphone stays dimmed.
  @ViewBuilder private var voiceButton: some View {
    #if os(iOS)
      Button {
        if dictation.isListening {
          dictation.stop()
        } else {
          let binding = $text
          Task { await dictation.start(after: text) { binding.wrappedValue = $0 } }
        }
      } label: {
        Image(systemName: dictation.isListening ? "waveform" : "mic")
          .font(.callout)
          .symbolEffect(.variableColor.iterative, isActive: dictation.isListening)
          .foregroundStyle(Color.alightLabel)
          .frame(width: 38, height: 38)
          .frame(width: 44, height: 44)
          .contentShape(Circle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(dictation.isListening ? "Stop dictation" : "Dictate")
      .errorBanner(dictation.failure)
      .onChange(of: replyingTo) { _, _ in dictation.stop() }
      .onDisappear { dictation.stop() }
    #else
      Image(systemName: "mic")
        .font(.callout)
        .foregroundStyle(Color.alightLabel.opacity(0.35))
        .frame(width: 38, height: 38)
        .frame(width: 44, height: 44)
        .accessibilityLabel("Voice input, not available on the Mac yet")
    #endif
  }

  /// Send, or stop while a reply is running and nothing is typed. One view
  /// for both, so the swap never fades one button out while the other fades
  /// in elsewhere. Text typed while a reply runs goes into it at once; the
  /// button's menu (a long press) holds it for the reply's next step
  /// instead (docs/DATA.md, Steering).
  private var actionButton: some View {
    let stops = ComposerRules.stops(isReplying: model.isReplying, draft: replyingTo == nil ? text : "")
    let steers = !stops && ComposerRules.steers(isReplying: model.isReplying)
    let lit = !stops && canSend
    return Button {
      if stops { onStop() } else { onSend() }
    } label: {
      Group {
        if model.isStopping {
          // The stop shows at once; the reply ends when the server has it.
          ProgressView().controlSize(.small)
        } else {
          Image(systemName: stops ? "stop.fill" : "paperplane.fill")
        }
      }
      .font(.callout)
      .frame(width: 38, height: 38)
      .foregroundStyle(lit ? Color.alightRaised : stops ? Color.alightLabel : Color.secondary)
      // Filled only once it does something: black to send, grey to stop;
      // no disc at all while there is nothing to send.
      .alightSurface(.tinted(lit ? Color.alightLabel : stops ? Color.alightRaised : Color.clear), in: Circle())
      .frame(width: 44, height: 44)
      .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .disabled((!stops && !canSend) || model.isStopping)
    .contextMenu {
      if steers, canSend {
        Button("Send Now", systemImage: "paperplane", action: onSend)
        Button("Send After This Step", systemImage: "clock.arrow.circlepath", action: onSendAtNextStep)
      }
    }
    .accessibilityLabel(model.isStopping ? "Stopping" : stops ? "Stop" : steers ? "Send into the reply" : "Send")
  }
}
