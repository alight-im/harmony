import HarmonyClient
import Foundation
import HarmonyCore

/// What of a page Paper edits and merges: its fields and its blocks as flat
/// lines (``PaperOutline``).
struct PaperPageState: Equatable, Sendable {
  var title: String
  var icon: String?
  /// The page it sits under; nil at the top.
  var parent: String?
  /// Its position among its siblings.
  var order: Double
  var lines: [PaperLine]
}

extension PaperPageState {
  /// The state of `record` as stored.
  init(_ record: PageRecord) {
    self.init(
      title: record.title, icon: record.icon, parent: record.parent, order: record.order,
      lines: PaperOutline.lines(of: record.blocks))
  }
}
