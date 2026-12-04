import AlightUIOutsiderUI
import SwiftUI

/// Every plugin of one shelf, pushed from its "›" title.
struct PluginListPage: View {
  let title: String
  let plugins: [Plugin]

  var body: some View {
    Form {
      ForEach(plugins) { PluginRow(plugin: $0) }
    }
    .formStyle(.grouped)
    .navigationTitle(title)
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
  }
}
