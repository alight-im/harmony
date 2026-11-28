import Foundation
import HarmonyCore

/// What Paper drags as plain text: a page of the tree or a block of a page,
/// told apart by a prefix (PAPER.md, Reordering pages; Selecting and moving
/// blocks).
enum PaperDragItem {
  static let pagePrefix = "paper-page:"
  static let blockPrefix = "paper-block:"

  static func page(_ id: String) -> String { pagePrefix + id }
  static func block(_ id: String) -> String { blockPrefix + id }

  /// The page id a dragged string carries, or nil.
  static func pageID(in text: String) -> String? {
    text.hasPrefix(pagePrefix) ? String(text.dropFirst(pagePrefix.count)) : nil
  }

  /// The block id a dragged string carries, or nil.
  static func blockID(in text: String) -> String? {
    text.hasPrefix(blockPrefix) ? String(text.dropFirst(blockPrefix.count)) : nil
  }
}
