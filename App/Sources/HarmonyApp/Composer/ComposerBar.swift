import HarmonyClient
import HarmonyUI
import SwiftUI

/// The glass composer surface: text field and the plus, model and
/// send/stop row. It holds no state of its own; ``DockedComposer`` wires it.
struct ComposerBar: View {
  let model: ConversationModel
  @Binding var text: String
  var editorProxy: ComposerEditorProxy
  var canSend: Bool
  var onSend: () -> Void
  var onStop: () -> Void
  /// A note above the field, such as why the last send failed.
  var notice: String?
  var onDismissNotice: () -> Void = {}
  /// Retries what the notice reports as failed; nil when there is nothing to retry.
  var onRetryNotice: (() -> Void)?
  var placeholder = "Ask Harmony"
  /// The files waiting to go with the message; nil where the composer takes none.
  var attachments: ComposerAttachments?
  @Environment(SendFlight.self) private var flight: SendFlight?
  /// The glass's frame in the window, for the add menu to line up with.
  @State private var glassFrame: CGRect?

  /// Inside the glass, around everything.
  static let padding: CGFloat = 8
  /// The plus, model and send row's height: its 44pt buttons.
  static let rowHeight: CGFloat = 44
  /// From the composer's bottom edge to the middle of its button row.
  static let rowCenterFromBottom: CGFloat = padding + rowHeight / 2

  var body: some View {
    VStack(spacing: 0) {
      if let notice {
        ComposerNoticeBanner(text: notice, onRetry: onRetryNotice, onDismiss: onDismissNotice)
          .padding(.bottom, 6)
          .transition(.opacity)
      }
      if let attachments {
        ComposerAttachmentStripView(attachments: attachments)
          .padding(.bottom, attachments.isEmpty ? 0 : 8)
      }
      ComposerTextView(
        text: $text, proxy: editorProxy, placeholder: placeholder,
        onSend: canSend ? onSend : nil
      )
      .onGeometryChange(for: CGRect.self) {
        $0.frame(in: .global)
      } action: { frame in
        flight?.source = frame
      }
      HStack(spacing: 0) {
        ComposerAddButton(attachments: attachments, composerFrame: glassFrame)
        ModelPickerChip(model: model, editor: editorProxy)
        Spacer()
        ContextIndicator(conversation: model.conversation)
        voiceButton
        actionButton
      }
      // Fixed, and the bar's last item: its middle sits exactly
      // `rowCenterFromBottom` above the bar's bottom edge, which is where
      // the sidebar puts its buttons.
      .frame(height: Self.rowHeight)
    }
    .padding(Self.padding)
    .background(
      Color.clear
        .contentShape(Rectangle())
        .onTapGesture { editorProxy.focus() }
    )
    .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    // The glass's frame, which the add menu lines up with.
    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { glassFrame = $0 }
    // After the glass so the composer grows with the banner instead of
    // jumping first and letting the banner catch up.
    .animation(.snappy(duration: 0.25), value: notice)
  }

  /// Voice input needs a transcription service HarmonyClient does not have
  /// yet, so the microphone shows disabled.
  private var voiceButton: some View {
    Image(systemName: "mic.fill")
      .font(.callout)
      .foregroundStyle(Color.harmonySurfaceForeground.opacity(0.35))
      .frame(width: 38, height: 38)
      .frame(width: 44, height: 44)
      .accessibilityLabel("Voice input, not available yet")
  }

  /// Send, or stop while a reply is running. One view for both, so the swap
  /// never fades one button out while the other fades in elsewhere.
  private var actionButton: some View {
    let stops = ComposerRules.stops(isReplying: model.isReplying)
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
      .foregroundStyle(lit ? Color.harmonySurface : stops ? Color.harmonySurfaceForeground : Color.secondary)
      .background(lit ? Color.harmonySurfaceForeground : Color.harmonySurface, in: Circle())
      .frame(width: 44, height: 44)
      .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .disabled((!stops && !canSend) || model.isStopping)
    .accessibilityLabel(model.isStopping ? "Stopping" : stops ? "Stop" : "Send")
  }
}
