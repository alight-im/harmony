import Foundation
import HarmonyCore

/// How Home orders the pages among their siblings (PAPER.md, Home).
enum PaperSort: String, CaseIterable, Identifiable, Sendable {
  /// The pages' own `order`, which dragging changes.
  case manual
  case title
  /// Last edited first.
  case edited

  var id: String { rawValue }

  var title: String {
    switch self {
    case .manual: "Manual"
    case .title: "Title"
    case .edited: "Last Edited"
    }
  }

  func sorted(_ pages: [PageRecord]) -> [PageRecord] {
    switch self {
    case .manual:
      pages.sorted { ($0.order, $0.title) < ($1.order, $1.title) }
    case .title:
      pages.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    case .edited:
      pages.sorted { $0.updated > $1.updated }
    }
  }
}
