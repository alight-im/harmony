import Foundation
import HarmonyCore
#if canImport(UIKit)
  import SwiftUI
  import UIKit

  /// One block's rich text, edited in place with a native `UITextView`
  /// (PAPER.md, Editing).
  struct PaperTextView: UIViewRepresentable {
    let line: PaperLine
    let document: PaperDocument

    func makeCoordinator() -> PaperTextCoordinator { PaperTextCoordinator() }

    func makeUIView(context: Context) -> PaperUITextView {
      let view = PaperUITextView(usingTextLayoutManager: true)
      view.coordinator = context.coordinator
      view.delegate = view
      view.backgroundColor = .clear
      view.isScrollEnabled = false
      view.textContainerInset = .zero
      view.textContainer.lineFragmentPadding = 0
      // Markdown shortcuts type plain quotes and dashes (PAPER.md, Editing).
      view.smartQuotesType = .no
      view.smartDashesType = .no
      view.adjustsFontForContentSizeCategory = true
      view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
      return view
    }

    func updateUIView(_ view: PaperUITextView, context: Context) {
      context.coordinator.update(line: line, document: document, view: view)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: PaperUITextView, context: Context) -> CGSize? {
      let width = proposal.width ?? 320
      let fitted = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
      return CGSize(width: width, height: max(fitted.height, uiView.font?.lineHeight ?? 22))
    }
  }

  /// The text view under ``PaperTextView``: it reports Backspace at the very
  /// start, which `UITextViewDelegate` never sees, and the hardware keys
  /// Paper handles itself.
  final class PaperUITextView: UITextView, UITextViewDelegate, PaperNativeTextView {
    weak var coordinator: PaperTextCoordinator?

    override func deleteBackward() {
      if selectedRange == NSRange(location: 0, length: 0) {
        coordinator?.deletedAtStart()
        return
      }
      super.deleteBackward()
    }

    override var keyCommands: [UIKeyCommand]? {
      let commands = [
        UIKeyCommand(input: "\t", modifierFlags: [], action: #selector(pressTab)),
        UIKeyCommand(input: "\t", modifierFlags: .shift, action: #selector(pressBacktab)),
        UIKeyCommand(input: UIKeyCommand.inputUpArrow, modifierFlags: [], action: #selector(pressUp)),
        UIKeyCommand(input: UIKeyCommand.inputDownArrow, modifierFlags: [], action: #selector(pressDown)),
        UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(pressEscape)),
      ]
      for command in commands { command.wantsPriorityOverSystemBehavior = true }
      return commands
    }

    @objc private func pressTab() { _ = coordinator?.handle(.tab) }
    @objc private func pressBacktab() { _ = coordinator?.handle(.backtab) }
    @objc private func pressEscape() { _ = coordinator?.handle(.escape) }

    @objc private func pressUp() {
      if coordinator?.handle(.up) == true { return }
      moveCaret(.up)
    }

    @objc private func pressDown() {
      if coordinator?.handle(.down) == true { return }
      moveCaret(.down)
    }

    /// The arrow's own movement, which the key command took over.
    private func moveCaret(_ direction: UITextLayoutDirection) {
      guard let range = selectedTextRange,
        let position = position(from: direction == .up ? range.start : range.end, in: direction, offset: 1)
      else { return }
      selectedTextRange = textRange(from: position, to: position)
    }

    // MARK: UITextViewDelegate

    func textViewDidChange(_ textView: UITextView) { coordinator?.textChanged() }

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
      coordinator?.shouldReplace(range, with: text) ?? true
    }

    func textViewDidBeginEditing(_ textView: UITextView) { coordinator?.didBeginEditing() }
    func textViewDidEndEditing(_ textView: UITextView) { coordinator?.didEndEditing() }
    func textViewDidChangeSelection(_ textView: UITextView) { coordinator?.selectionChanged() }

    // MARK: PaperNativeTextView

    var paperText: NSAttributedString { attributedText ?? NSAttributedString() }

    func setPaperText(_ text: NSAttributedString, selection: NSRange?) {
      attributedText = text
      if let selection { selectedRange = selection }
      invalidateIntrinsicContentSize()
    }

    var paperSelection: NSRange {
      get { selectedRange }
      set { selectedRange = newValue }
    }

    var paperTypingAttributes: [NSAttributedString.Key: Any] {
      get { typingAttributes }
      set { typingAttributes = newValue }
    }

    var paperIsFocused: Bool { isFirstResponder }
    func paperFocus() { becomeFirstResponder() }
    func paperResign() { resignFirstResponder() }

    var paperIsOnFirstLine: Bool {
      guard let range = selectedTextRange else { return true }
      return caretRect(for: range.start).minY <= caretRect(for: beginningOfDocument).minY + 1
    }

    var paperIsOnLastLine: Bool {
      guard let range = selectedTextRange else { return true }
      return caretRect(for: range.end).maxY >= caretRect(for: endOfDocument).maxY - 1
    }
  }
#endif
