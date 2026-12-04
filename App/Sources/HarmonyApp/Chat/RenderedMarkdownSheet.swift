import AlightUIOutsiderUI
import SwiftUI

/// A tool call's Markdown text, rendered the way messages are.
struct RenderedMarkdownSheet: View {
  var title: String
  var text: String
  @Environment(\.dismiss) private var dismiss
  @State private var copied = false

  var body: some View {
    NavigationStack {
      ScrollView {
        MarkdownTextView(text: text)
          .textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(20)
      }
      .navigationTitle(title)
      .sheetPage()
      #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
      #endif
      .toolbar {
        ToolbarItem(placement: .primaryAction) {
          Button(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "square.on.square") {
            MessageClipboard.copy(text)
            copied = true
          }
          .contentTransition(.symbolEffect(.replace))
          .task(id: copied) {
            guard copied else { return }
            await Task.sleepUnlessCancelled(for: .seconds(1.5))
            copied = false
          }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
    }
  }
}
