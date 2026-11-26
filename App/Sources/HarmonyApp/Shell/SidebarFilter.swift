import Foundation
import HarmonyClient
import HarmonyCore

/// Narrows conversation sections to those whose title matches a search.
enum SidebarFilter {
  /// `sections` with only the conversations whose title matches `query` as a
  /// ``SearchQuery``. A blank query keeps everything.
  static func apply(_ query: String, to sections: ConversationSections) -> ConversationSections {
    let query = SearchQuery(query)
    guard !query.isEmpty else { return sections }
    func matches(_ conversation: ConversationRecord) -> Bool {
      query.matches(conversation.title)
    }
    return ConversationSections(
      (sections.pinned + sections.recent + sections.archived).filter(matches))
  }
}
