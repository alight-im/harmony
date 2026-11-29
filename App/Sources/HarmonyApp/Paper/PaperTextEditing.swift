import Foundation
import HarmonyCore
import SwiftUI
/// What the block being edited offers the keyboard toolbar: Paper's text
/// views adopt it and register with their ``PaperDocument`` while focused.
@MainActor
protocol PaperTextEditing: AnyObject {
  /// Toggles `style` on the selection, or for what is typed next when
  /// nothing is selected.
  func apply(_ style: PaperTextStyle)
  /// Makes the selection a link to `url`, or inserts `url` linked to itself
  /// when nothing is selected.
  func insertLink(_ url: String)
  /// Inserts `title` linked to the page `page` at the cursor (PAPER.md,
  /// Editing: Mention).
  func insertMention(title: String, page: String)
  /// Ends editing and puts the keyboard away.
  func endEditing()
  /// Shows `content` in the keyboard's place, at the keyboard's size, the
  /// block keeping its cursor; nil brings the keyboard back. Answers
  /// whether it could (on the Mac there is no keyboard to replace).
  func showInPlaceOfKeyboard(_ content: AnyView?) -> Bool
}
