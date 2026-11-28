import HarmonyUI
import SwiftUI

/// The full reasoning text of a reply.
///
/// A system list, so the sheet it sits in stays glass at partial detents and
/// turns opaque at large without a painted background.
struct ThoughtProcessView: View {
  var content: String

  var body: some View {
    List {
      Text(InlineMarkdown.attributed(content))
        .font(.body)
        .textSelection(.enabled)    }
    .transaction { $0.animation = nil }
    .navigationTitle("Thought Process")
    .sheetPage()
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
  }
}
