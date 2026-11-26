import HarmonyPluginKit
import HarmonyPluginWire
import KwiftUI

/// One page: its title, editable, and its text.
struct AlightPageView: View {
  let page: PluginPage
  let close: @MainActor @Sendable () -> Void

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        Button("‹ Pages", action: close)
        Text(page.icon ?? "📄").font(.largeTitle)
        TextField(
          "Untitled",
          text: Binding(
            get: { page.title },
            set: { title in
              var edited = page
              edited.title = title
              MainActor.assumeIsolated { HarmonyPages.save(edited) }
            })
        )
        .font(.title)
        ForEach(Array(AlightBlocks.paragraphs(page.blocks).enumerated()), id: \.offset) { _, paragraph in
          Text(paragraph)
        }
        let children = HarmonyPages.children(of: page.id)
        if !children.isEmpty {
          Text("Subpages").font(.headline).padding(.top, 8)
          ForEach(children, id: \.id) { child in
            Text("\(child.icon ?? "📄") \(child.title.isEmpty ? "Untitled" : child.title)")
          }
        }
      }
      .padding(20)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}
