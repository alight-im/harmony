import AlightUIOutsiderUI
import SwiftUI

/// Every plugin of one shelf, pushed from its "›" title.
struct PluginListPage: View {
  let title: String
  let plugins: [Plugin]

  var body: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 0) {
        ForEach(plugins) { PluginRow(plugin: $0) }
      }
      .padding(.horizontal, 20)
    }
    .alightSurface(.page)
    .navigationTitle(title)
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
  }
}
