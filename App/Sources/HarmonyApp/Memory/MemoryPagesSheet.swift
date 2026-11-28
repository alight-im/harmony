import HarmonyClient
import HarmonyCore
import HarmonyUI
import SwiftUI

/// Every memory page, for when the Memory screen shows only the first few.
struct MemoryPagesSheet: View {
  let model: MemoryModel
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      Form {
        Section {
          ForEach(model.pages) { page in
            MemoryPageLink(model: model, page: page)
          }
        }
      }
      .navigationTitle("Pages (\(model.pages.count))")
      .sheetPage()
      #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
      #endif
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
    }
  }
}
