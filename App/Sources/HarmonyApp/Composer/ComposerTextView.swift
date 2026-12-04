import SwiftUI

#if os(iOS) && !targetEnvironment(macCatalyst)
  import Logging
  import UIKit

  /// Multiline editor backed by a UIKit `UITextView` (SwiftUI's `TextField`
  /// had unreliable selection). It lives inside the composer's rounded
  /// surface: no chrome of its own, full width, growing vertically from one
  /// line to a maximum and then scrolling.
  struct ComposerTextView: View {
    @Binding var text: String
    var proxy: ComposerEditorProxy?
    var placeholder = "Ask anything"
    /// Return sends; shift-Return inserts a newline.
    var onSend: (() -> Void)?
    /// Room kept at the start of the first line for what sits inline
    /// before the text (the mentioned Apps); the text flows after it.
    var leadingWidth: CGFloat = 0
    /// Backspace with nothing before the cursor (takes out a mention).
    var onDeleteAtStart: (() -> Void)?
    /// Padding lives inside the text view so the whole padded region is editable.
    static let contentInset = UIEdgeInsets(top: 10, left: 6, bottom: 10, right: 6)

    private var lineHeight: CGFloat { UIFont.preferredFont(forTextStyle: .body).lineHeight }
    private var verticalInset: CGFloat { Self.contentInset.top + Self.contentInset.bottom }

    var body: some View {
      ComposerTextEditor(
        text: $text, proxy: proxy, placeholder: placeholder, onSend: onSend,
        leadingWidth: leadingWidth, onDeleteAtStart: onDeleteAtStart,
        minHeight: ceil(lineHeight) + verticalInset, maxHeight: ceil(lineHeight * 8) + verticalInset
      )
      .frame(maxWidth: .infinity)
    }
  }

  /// A plain text view that sends on Return and breaks the line on shift-Return.
  final class ComposerUITextView: UITextView {
    var onSend: (() -> Void)?
    var onDeleteAtStart: (() -> Void)?
    /// The resting placeholder centers between the plus and microphone;
    /// once composing starts it becomes ordinary left-aligned field copy.
    var placeholderCenter: NSLayoutConstraint?
    var placeholderLeading: NSLayoutConstraint?

    override func deleteBackward() {
      if selectedRange == NSRange(location: 0, length: 0), let onDeleteAtStart {
        onDeleteAtStart()
        return
      }
      super.deleteBackward()
    }
    /// Shown while the view holds no text.
    weak var placeholderLabel: UILabel?

    /// Every edit lays the view out again, whichever way the text came in
    /// (typing, marked text, dictation, paste or a binding), so the placeholder
    /// is settled here rather than only in delegate callbacks.
    override func layoutSubviews() {
      super.layoutSubviews()
      showPlaceholderIfEmpty()
    }

    override var text: String! {
      didSet { showPlaceholderIfEmpty() }
    }

    func showPlaceholderIfEmpty() {
      placeholderLabel?.isHidden = hasText
    }

    override var keyCommands: [UIKeyCommand]? {
      let send = UIKeyCommand(input: "\r", modifierFlags: [], action: #selector(handleReturn))
      send.wantsPriorityOverSystemBehavior = true
      let newline = UIKeyCommand(input: "\r", modifierFlags: .shift, action: #selector(handleShiftReturn))
      newline.wantsPriorityOverSystemBehavior = true
      return [send, newline]
    }

    /// Logs what takes the keyboard away, so a keyboard that goes down when
    /// it should not can be traced.
    override func resignFirstResponder() -> Bool {
      let stack = Thread.callStackSymbols.dropFirst().prefix(20).joined(separator: " | ")
      Self.logger.debug("composer resigning", metadata: ["stack": "\(stack)"])
      return super.resignFirstResponder()
    }

    private static let logger = Logger(label: "harmony.keyboard")

    @objc private func handleReturn() { onSend?() }
    @objc private func handleShiftReturn() { insertText("\n") }
  }

  private struct ComposerTextEditor: UIViewRepresentable {
    @Binding var text: String
    var proxy: ComposerEditorProxy?
    let placeholder: String
    let onSend: (() -> Void)?
    let leadingWidth: CGFloat
    let onDeleteAtStart: (() -> Void)?
    let minHeight: CGFloat
    let maxHeight: CGFloat

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
      let textView = ComposerUITextView()
      textView.onSend = onSend
      textView.delegate = context.coordinator
      textView.font = UIFont.preferredFont(forTextStyle: .body)
      textView.adjustsFontForContentSizeCategory = true
      textView.backgroundColor = .clear
      textView.textContainerInset = ComposerTextView.contentInset
      textView.textContainer.lineFragmentPadding = 0
      textView.textContainer.widthTracksTextView = true
      textView.isScrollEnabled = false
      textView.isEditable = true
      textView.isSelectable = true
      textView.keyboardDismissMode = .interactive
      textView.textColor = .label
      textView.tintColor = .label
      // Keep autocorrect while typing, but no spell-check suggestions or red underlines.
      textView.autocorrectionType = .yes
      textView.spellCheckingType = .no
      textView.setContentHuggingPriority(.required, for: .vertical)
      textView.setContentCompressionResistancePriority(.required, for: .vertical)
      textView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
      textView.setContentHuggingPriority(.defaultLow, for: .horizontal)
      textView.text = text
      proxy?.textView = textView

      let label = UILabel()
      label.text = placeholder
      label.font = textView.font
      // Stronger than the system's secondary label (60%) so it reads clearly
      // on the glass, still plainly a placeholder.
      label.textColor = UIColor.label.withAlphaComponent(0.72)
      label.textAlignment = .center
      label.translatesAutoresizingMaskIntoConstraints = false
      textView.addSubview(label)
      let center = label.centerXAnchor.constraint(equalTo: textView.centerXAnchor)
      let leading = label.leadingAnchor.constraint(
        equalTo: textView.leadingAnchor, constant: ComposerTextView.contentInset.left)
      leading.isActive = false
      textView.placeholderCenter = center
      textView.placeholderLeading = leading
      NSLayoutConstraint.activate([
        center,
        label.topAnchor.constraint(equalTo: textView.topAnchor, constant: ComposerTextView.contentInset.top),
        label.widthAnchor.constraint(
          lessThanOrEqualTo: textView.widthAnchor,
          constant: -(ComposerTextView.contentInset.left + ComposerTextView.contentInset.right)),
      ])
      textView.placeholderLabel = label
      textView.showPlaceholderIfEmpty()
      return textView
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
      context.coordinator.parent = self
      proxy?.textView = uiView
      (uiView as? ComposerUITextView)?.onSend = onSend
      // Never reassign while the user is mid-composition (IME, dictation,
      // autocorrect): doing so drops or duplicates characters. Clearing the
      // field after a send ends the composition first.
      if text.isEmpty, uiView.hasText {
        uiView.unmarkText()
        uiView.text = ""
      } else if uiView.text != text, uiView.markedTextRange == nil {
        let selected = uiView.selectedRange
        uiView.text = text
        uiView.selectedRange = NSRange(location: min(selected.location, (text as NSString).length), length: 0)
      }
      if let textView = uiView as? ComposerUITextView {
        textView.placeholderLabel?.text = placeholder
        textView.showPlaceholderIfEmpty()
        textView.onDeleteAtStart = onDeleteAtStart
        // What sits inline before the text keeps its place on the first line.
        let room = leadingWidth > 0 ? leadingWidth + 4 : 0
        let paths = room > 0 ? [UIBezierPath(rect: CGRect(x: 0, y: 0, width: room, height: textView.font?.lineHeight ?? 22))] : []
        if textView.textContainer.exclusionPaths != paths { textView.textContainer.exclusionPaths = paths }
        let centeredAtRest = !(proxy?.isFocused ?? false) && !(proxy?.isOpen ?? false)
        textView.placeholderCenter?.isActive = centeredAtRest
        textView.placeholderLeading?.isActive = !centeredAtRest
        textView.placeholderCenter?.constant = centeredAtRest ? room / 2 : 0
        textView.placeholderLeading?.constant = ComposerTextView.contentInset.left + room
        textView.placeholderLabel?.textAlignment = centeredAtRest ? .center : .natural
      }
      let width = uiView.bounds.width
      if width > 0 {
        let fitting = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        let shouldScroll = fitting.height > maxHeight + 0.5
        if uiView.isScrollEnabled != shouldScroll { uiView.isScrollEnabled = shouldScroll }
      }
    }

    /// The width is the parent's; only the height tracks the content, between
    /// one line and the cap, so the composer grows upward and never sideways.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
      let width: CGFloat
      if let proposed = proposal.width, proposed.isFinite, proposed > 0 {
        width = proposed
      } else if uiView.bounds.width > 0 {
        width = uiView.bounds.width
      } else {
        return nil
      }
      let fitting = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
      return CGSize(width: width, height: min(max(ceil(fitting.height), minHeight), maxHeight))
    }

    final class Coordinator: NSObject, UITextViewDelegate {
      var parent: ComposerTextEditor

      init(_ parent: ComposerTextEditor) { self.parent = parent }

      func textViewDidBeginEditing(_ textView: UITextView) {
        #if DEBUG
          FrameTimingLog.shared.begin("composer opening")
        #endif
        parent.proxy?.focusChanged(true)
      }

      func textViewDidEndEditing(_ textView: UITextView) {
        parent.proxy?.focusChanged(false)
      }

      func textViewDidChange(_ textView: UITextView) {
        if parent.text != textView.text { parent.text = textView.text }
        (textView as? ComposerUITextView)?.showPlaceholderIfEmpty()
      }
    }
  }
#else
  /// The Mac composer field: one to eight lines, Return sends, Option-Return breaks the line.
  struct ComposerTextView: View {
    @Binding var text: String
    var proxy: ComposerEditorProxy?
    var placeholder = "Ask anything"
    var onSend: (() -> Void)?
    /// The Mac shows mentions above the field, not inline.
    var leadingWidth: CGFloat = 0
    var onDeleteAtStart: (() -> Void)?
    @FocusState private var isFocused: Bool

    var body: some View {
      TextField(placeholder, text: $text, axis: .vertical)
        .lineLimit(1...8)
        .textFieldStyle(.plain)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 6)
        .padding(.vertical, 10)
        .focused($isFocused)
        .onSubmit { onSend?() }
    }
  }
#endif
