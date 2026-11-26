import HarmonyClient
import HarmonyCore
import SwiftUI

/// A memory page's row: its title and summary, opening the page.
struct MemoryPageLink: View {
  let model: MemoryModel
  let page: MemoryPageRecord

  var body: some View {
    NavigationLink {
      MemoryPageView(model: model, pageID: page.page)
    } label: {
      VStack(alignment: .leading, spacing: 3) {
        Text(page.title).font(.callout.weight(.medium))
        if !page.summary.isEmpty {
          Text(page.summary)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(2)
        }
      }
      .padding(.vertical, 2)
    }
  }
}
