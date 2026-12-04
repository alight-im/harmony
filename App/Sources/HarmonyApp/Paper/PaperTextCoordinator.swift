import HarmonyClient
import Foundation
import HarmonyCore
import SwiftUI

/// What Paper needs of a platform text view (`UITextView` on iOS,
/// `NSTextView` on the Mac), so one ``PaperTextCoordinator`` drives both.
@MainActor
protocol PaperNativeTextView: AnyObject {
  var paperText: NSAttributedString { get }
  /// Replaces the text without reporting a change, keeping `selection`
  /// when given.
  func setPaperText(_ text: NSAttributedString, selection: NSRange?)
  var paperSelection: NSRange { get set }
  var paperTypingAttributes: [NSAttributedString.Key: Any] { get set }
  var paperIsFocused: Bool { get }
  func paperFocus()
  func paperResign()
  /// Shows `content` instead of the keyboard; nil brings it back. Answers
  /// whether the platform has a keyboard to replace.
  func paperReplaceKeyboard(with content: AnyView?) -> Bool
  /// Whether the cursor is on the text's first line.
  var paperIsOnFirstLine: Bool { get }
  /// Whether the cursor is on the text's last line.
  var paperIsOnLastLine: Bool { get }
}

/// A key Paper's editor handles itself (PAPER.md, Editing).
enum PaperKey {
  case tab, backtab, up, down, escape
}

/// Drives one block's text view: keeps it showing the block's Markdown,
/// reports what is typed, carries out Return, Backspace at the start, Tab,
/// the arrows and focus requests, and applies the formatting toolbar's
/// styles (PAPER.md, Editing).
@MainActor
final class PaperTextCoordinator: NSObject, PaperTextEditing {
  private(set) var lineID = ""
  private(set) var appearance = PaperTextAppearance(line: PaperLine(id: "", kind: .text))
  weak var document: PaperDocument?
  weak var view: (any PaperNativeTextView)?
  /// The Markdown the view shows, as last set or reported.
  private var shownMarkdown: String?
  private var scheduledFocus: PaperFocusRequest?

  /// Brings the view up to `line` and carries out a focus request for it.
  func update(line: PaperLine, document: PaperDocument, view: any PaperNativeTextView) {
    self.document = document
    self.view = view
    lineID = line.id
    let appearance = PaperTextAppearance(line: line)
    if line.text != shownMarkdown || appearance != self.appearance {
      self.appearance = appearance
      shownMarkdown = line.text
      let text = PaperAttributedText.attributed(line.text, appearance: appearance)
      let selection = view.paperIsFocused ? clamped(view.paperSelection, to: text.length) : nil
      view.setPaperText(text, selection: selection)
      view.paperTypingAttributes = PaperAttributedText.attributes([], link: nil, appearance)
    }
    requestFocusIfNeeded()
  }

  /// SwiftUI can update a newly split block before UIKit attaches it.
  /// Keep the request live until that view actually owns the keyboard.
  func requestFocusIfNeeded() {
    guard let document, let request = document.focusRequest,
          request.target == .line(lineID), scheduledFocus != request else { return }
    document.mountedFocus = request
    scheduledFocus = request
    Task { @MainActor [weak self, weak document] in
      guard let self, scheduledFocus == request else { return }
      scheduledFocus = nil
      guard let document, self.document === document, document.focusRequest == request,
            request.target == .line(lineID), let view else { return }
      view.paperFocus()
      guard view.paperIsFocused, document.focusRequest == request else { return }
      placeCaret(request.caret, in: view)
      document.didFocus(request.target)
    }
  }

  private func placeCaret(_ caret: PaperCaret, in view: any PaperNativeTextView) {
    let length = view.paperText.length
    switch caret {
    case .start: view.paperSelection = NSRange(location: 0, length: 0)
    case .end: view.paperSelection = NSRange(location: length, length: 0)
    case .offset(let offset): view.paperSelection = NSRange(location: min(max(0, offset), length), length: 0)
    }
    selectionChanged()
  }

  private func clamped(_ range: NSRange, to length: Int) -> NSRange {
    let location = min(range.location, length)
    return NSRange(location: location, length: min(range.length, length - location))
  }

  // MARK: Events from the view

  /// The person changed the text.
  func textChanged() {
    guard let view, let document else { return }
    let markdown = PaperAttributedText.markdown(view.paperText)
    shownMarkdown = markdown
    document.updateText(lineID, markdown: markdown)
    selectionChanged()
  }

  /// Whether the view should replace `range` with `string` itself: Return
  /// splits the block and pasted lines become blocks, so those it should not.
  func shouldReplace(_ range: NSRange, with string: String) -> Bool {
    if (string == "/" || string == "@"), let document, let view, range.length == 0,
       range.location == 0 || (range.location <= view.paperText.length &&
         (view.paperText.string as NSString).substring(to: range.location).last?.isWhitespace == true) {
      document.shortcut = string == "/" ? .insert : .mention
      return false
    }
    guard string.contains(where: \.isNewline), let view, let document else { return true }
    let text = view.paperText
    guard range.location <= text.length, range.length <= text.length - range.location else { return false }
    let before = PaperAttributedText.markdown(text.attributedSubstring(from: NSRange(location: 0, length: range.location)))
    let afterStart = range.location + range.length
    let after = PaperAttributedText.markdown(
      text.attributedSubstring(from: NSRange(location: afterStart, length: text.length - afterStart)))
    if string.count == 1, string.first?.isNewline == true {
      document.split(lineID, before: before, after: after)
    } else {
      document.paste(lineID, before: before, pasted: string.components(separatedBy: .newlines), after: after)
    }
    return false
  }

  /// Backspace with the cursor at the very start.
  func deletedAtStart() {
    document?.backspaceAtStart(lineID)
  }

  /// A key Paper handles; answers whether it did.
  func handle(_ key: PaperKey) -> Bool {
    guard let document, let view else { return false }
    switch key {
    case .tab:
      document.indent([lineID])
    case .backtab:
      document.outdent([lineID])
    case .up:
      guard view.paperIsOnFirstLine else { return false }
      document.focusPrevious(from: lineID)
    case .down:
      guard view.paperIsOnLastLine else { return false }
      document.focusNext(from: lineID)
    case .escape:
      document.endEditing()
    }
    return true
  }

  func didBeginEditing() {
    guard let document else { return }
    document.focusedLineID = lineID
    document.isTitleFocused = false
    document.activeEditor = self
    selectionChanged()
  }

  func didEndEditing() {
    guard let document else { return }
    if document.focusedLineID == lineID { document.focusedLineID = nil }
  }

  /// The selection moved: the toolbar's styles and the mention under it follow.
  func selectionChanged() {
    guard let view, let document, view.paperIsFocused else { return }
    let selection = view.paperSelection
    document.selectionStyles =
      selection.length == 0
      ? PaperAttributedText.styles(in: view.paperTypingAttributes)
      : PaperAttributedText.styles(of: view.paperText, in: selection)
    document.mentionUnderCursor = PaperAttributedText.mentionedPage(in: view.paperText, at: selection.location)
  }

  // MARK: PaperTextEditing

  func apply(_ style: PaperTextStyle) {
    guard let view else { return }
    let range = view.paperSelection
    if range.length == 0 {
      var styles = PaperAttributedText.styles(in: view.paperTypingAttributes)
      if styles.contains(style) { styles.remove(style) } else { styles.insert(style) }
      view.paperTypingAttributes = PaperAttributedText.attributes(styles.subtracting([.link]), link: nil, appearance)
      selectionChanged()
      return
    }
    let restyled = PaperAttributedText.toggling(style, in: range, of: view.paperText, appearance: appearance)
    view.setPaperText(restyled, selection: range)
    textChanged()
  }

  func insertLink(_ url: String) {
    guard let view else { return }
    let range = view.paperSelection
    if range.length == 0 {
      insert(url, styles: [.link], link: url)
    } else {
      let linked = PaperAttributedText.toggling(.link, in: range, of: view.paperText, appearance: appearance, link: url)
      view.setPaperText(linked, selection: range)
      textChanged()
    }
  }

  func insertMention(title: String, page: String) {
    insert(title, styles: [.link], link: PaperMention.link(to: page))
  }

  func endEditing() {
    view?.paperResign()
  }

  func showInPlaceOfKeyboard(_ content: AnyView?) -> Bool {
    view?.paperReplaceKeyboard(with: content) ?? false
  }

  /// Inserts `string` with `styles` at the selection, followed by a plain
  /// space so typing goes on unstyled.
  private func insert(_ string: String, styles: Set<PaperTextStyle>, link: String?) {
    guard let view else { return }
    let range = clamped(view.paperSelection, to: view.paperText.length)
    let text = NSMutableAttributedString(attributedString: view.paperText)
    let inserted = NSMutableAttributedString(
      string: string, attributes: PaperAttributedText.attributes(styles, link: link, appearance))
    inserted.append(NSAttributedString(string: " ", attributes: PaperAttributedText.attributes([], link: nil, appearance)))
    text.replaceCharacters(in: range, with: inserted)
    view.setPaperText(text, selection: NSRange(location: range.location + inserted.length, length: 0))
    textChanged()
  }
}
