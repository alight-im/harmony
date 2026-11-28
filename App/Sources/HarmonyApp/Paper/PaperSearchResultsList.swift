import Foundation
import HarmonyCore
import SwiftUI

/// Search's results (PAPER.md, Search): each page's icon, title and parent,
/// and for a content match the matching block's text with the query's
/// words highlighted.
struct PaperSearchResultsList: View {
  let results: [PaperSearchResult]
  let query: String
  let onOpen: (PaperSearchResult) -> Void
  @Environment(AppModel.self) private var app

  var body: some View {
    if results.isEmpty {
      ContentUnavailableView.search(text: query)
    } else {
      Section(results.count == 1 ? "1 page" : "\(results.count) pages") {
        ForEach(results) { result in
          Button {
            onOpen(result)
          } label: {
            HStack(alignment: .top, spacing: 10) {
              PaperPageIcon(icon: result.page.icon)
              VStack(alignment: .leading, spacing: 3) {
                Text(highlighted(result.page.title)).lineLimit(1)
                if let parent = result.page.parent.flatMap(app.paper.page) {
                  Text(parent.title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                if let snippet = result.snippet {
                  Text(highlighted(snippet))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                }
              }
            }
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
        }
      }
    }
  }

  /// `text` with each of the query's words in bold and tinted.
  private func highlighted(_ text: String) -> AttributedString {
    var attributed = AttributedString(text)
    for word in PaperSearch.words(of: query) {
      var searchStart = attributed.startIndex
      while searchStart < attributed.endIndex,
        let range = attributed[searchStart...].range(of: word, options: [.caseInsensitive, .diacriticInsensitive])
      {
        attributed[range].inlinePresentationIntent = .stronglyEmphasized
        attributed[range].foregroundColor = .accentColor
        searchStart = range.upperBound
      }
    }
    return attributed
  }
}
