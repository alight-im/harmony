import Foundation
import HarmonyCore
/// Where the cursor goes in a block's text when Paper moves focus to it.
enum PaperCaret: Equatable, Sendable {
  case start
  case end
  /// This many UTF-16 units into the block's shown text.
  case offset(Int)
}

/// Where Paper's keyboard focus should go: the title, or one block's text.
enum PaperFocusTarget: Hashable, Sendable {
  case title
  case line(String)
}

/// A request to move the keyboard focus, which the text view of its target
/// carries out once: a new ``token`` is a new request, even to the same place.
struct PaperFocusRequest: Equatable, Sendable {
  var target: PaperFocusTarget
  var caret: PaperCaret
  var token: Int
}
