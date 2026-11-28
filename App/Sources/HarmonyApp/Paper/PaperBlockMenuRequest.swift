import Foundation
import HarmonyCore
/// A request to show the block menu (PAPER.md, Editing; Selecting and
/// moving blocks): for **+** (insert at the block), turn into, or a
/// block's handle (its actions too).
struct PaperBlockMenuRequest: Equatable, Identifiable {
  enum Mode: Equatable {
    /// **+**: an empty text block turns, any other gets a new block below.
    case insert
    /// Turn into: the block changes kind.
    case turnInto
    /// The handle: turn into, and the block's actions.
    case block
  }

  /// The block it is for; nil to add at the end of the page.
  var lineID: String?
  var mode: Mode

  var id: String { "\(mode)-\(lineID ?? "end")" }
}
