import Foundation
import HarmonyCore
/// A page's editable state at one moment, for undo and redo.
struct PaperDocumentSnapshot: Equatable, Sendable {
  var title: String
  var icon: String?
  var lines: [PaperLine]
  /// The block being edited then, so undo goes back to it.
  var focusedLineID: String?
}
