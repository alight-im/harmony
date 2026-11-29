import Foundation
import HarmonyCore
#if os(macOS)
  import AppKit
  import SwiftUI

  /// One block's rich text, edited in place with a native `NSTextView`
  /// (PAPER.md, Editing).
  struct PaperTextView: NSViewRepresentable {
    let line: PaperLine
    let document: PaperDocument

    func makeCoordinator() -> PaperTextCoordinator { PaperTextCoordinator() }

    func makeNSView(context: Context) -> PaperNSTextView {
      let view = PaperNSTextView(usingTextLayoutManager: false)
      view.coordinator = context.coordinator
      view.delegate = view
      view.drawsBackground = false
      view.isRichText = true
      view.allowsUndo = false
      view.isVerticallyResizable = false
      view.isHorizontallyResizable = false
      view.textContainerInset = .zero
      view.textContainer?.lineFragmentPadding = 0
      view.textContainer?.widthTracksTextView = true
      // Markdown shortcuts type plain quotes and dashes (PAPER.md, Editing).
      view.isAutomaticQuoteSubstitutionEnabled = false
      view.isAutomaticDashSubstitutionEnabled = false
      view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
      return view
    }

    func updateNSView(_ view: PaperNSTextView, context: Context) {
      context.coordinator.update(line: line, document: document, view: view)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: PaperNSTextView, context: Context) -> CGSize? {
      let width = proposal.width ?? 480
      return CGSize(width: width, height: nsView.fittingHeight(width: width))
    }
  }

  /// The text view under ``PaperTextView``: it reports focus, and hands
  /// Return, Backspace at the start, Tab and the arrows to its coordinator.
  final class PaperNSTextView: NSTextView, NSTextViewDelegate, PaperNativeTextView {
    weak var coordinator: PaperTextCoordinator?

    /// The height the text takes at `width`.
    func fittingHeight(width: CGFloat) -> CGFloat {
      guard let layoutManager, let textContainer else { return 22 }
      textContainer.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
      layoutManager.ensureLayout(for: textContainer)
      let used = layoutManager.usedRect(for: textContainer).height
      let lineHeight = layoutManager.defaultLineHeight(for: font ?? .preferredFont(forTextStyle: .body))
      return ceil(max(used, lineHeight))
    }

    override func becomeFirstResponder() -> Bool {
      let became = super.becomeFirstResponder()
      if became { coordinator?.didBeginEditing() }
      return became
    }

    override func resignFirstResponder() -> Bool {
      let resigned = super.resignFirstResponder()
      if resigned { coordinator?.didEndEditing() }
      return resigned
    }

    // MARK: NSTextViewDelegate

    func textDidChange(_ notification: Notification) { coordinator?.textChanged() }

    func textViewDidChangeSelection(_ notification: Notification) { coordinator?.selectionChanged() }

    func textView(
      _ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange, replacementString: String?
    ) -> Bool {
      guard let replacementString else { return true }
      return coordinator?.shouldReplace(affectedCharRange, with: replacementString) ?? true
    }

    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
      guard let coordinator else { return false }
      switch commandSelector {
      case #selector(insertNewline(_:)):
        return !coordinator.shouldReplace(selectedRange(), with: "\n")
      case #selector(deleteBackward(_:)) where selectedRange() == NSRange(location: 0, length: 0):
        coordinator.deletedAtStart()
        return true
      case #selector(insertTab(_:)): return coordinator.handle(.tab)
      case #selector(insertBacktab(_:)): return coordinator.handle(.backtab)
      case #selector(moveUp(_:)): return coordinator.handle(.up)
      case #selector(moveDown(_:)): return coordinator.handle(.down)
      case #selector(cancelOperation(_:)): return coordinator.handle(.escape)
      default: return false
      }
    }

    // MARK: PaperNativeTextView

    var paperText: NSAttributedString { attributedString() }

    func setPaperText(_ text: NSAttributedString, selection: NSRange?) {
      textStorage?.setAttributedString(text)
      if let selection { setSelectedRange(selection) }
      invalidateIntrinsicContentSize()
    }

    var paperSelection: NSRange {
      get { selectedRange() }
      set { setSelectedRange(newValue) }
    }

    var paperTypingAttributes: [NSAttributedString.Key: Any] {
      get { typingAttributes }
      set { typingAttributes = newValue }
    }

    var paperIsFocused: Bool { window?.firstResponder === self }
    func paperFocus() { window?.makeFirstResponder(self) }
    func paperResign() { window?.makeFirstResponder(nil) }
    func paperReplaceKeyboard(with content: AnyView?) -> Bool { false }

    var paperIsOnFirstLine: Bool { lineRect(at: selectedRange().location).minY <= lineRect(at: 0).minY + 1 }

    var paperIsOnLastLine: Bool {
      let end = selectedRange().location + selectedRange().length
      return lineRect(at: end).maxY >= lineRect(at: (string as NSString).length).maxY - 1
    }

    /// The line fragment holding the character at `location`.
    private func lineRect(at location: Int) -> NSRect {
      guard let layoutManager, layoutManager.numberOfGlyphs > 0 else { return .zero }
      let glyph = min(layoutManager.glyphIndexForCharacter(at: location), layoutManager.numberOfGlyphs - 1)
      return layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
    }
  }
#endif
