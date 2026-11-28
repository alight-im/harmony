import Foundation
import HarmonyCore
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
}
