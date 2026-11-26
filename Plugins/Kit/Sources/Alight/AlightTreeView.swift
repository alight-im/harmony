import HarmonyPluginKit
import HarmonyPluginWire
import KwiftUI

/// Every page, nested under its parent.
struct AlightTreeView: View {
  let open: @MainActor @Sendable (String) -> Void

  var body: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 2) {
        HStack {
          Text("Pages")
            .font(.largeTitle)
            .bold()
          Spacer()
          Button("New page") { open(HarmonyPages.create(title: "Untitled").id) }
        }
        .padding(.bottom, 12)
        if !HarmonyPages.isLoaded {
          Text("Loading…").foregroundStyle(.secondary)
        } else if HarmonyPages.all.isEmpty {
          Text("No pages yet.").foregroundStyle(.secondary)
        }
        ForEach(rows, id: \.page.id) { row in
          Button { open(row.page.id) } label: {
            HStack(spacing: 10) {
              Text(row.page.icon ?? "📄")
              Text(row.page.title.isEmpty ? "Untitled" : row.page.title)
                .lineLimit(1)
              Spacer()
            }
            .padding(.vertical, 10)
            .padding(.leading, CGFloat(row.depth) * 18)
          }
        }
      }
      .padding(20)
    }
  }

  /// The pages in tree order, with how deep each sits.
  @MainActor
  private var rows: [(page: PluginPage, depth: Int)] {
    var result: [(page: PluginPage, depth: Int)] = []
    @MainActor func walk(_ parent: String?, _ depth: Int) {
      for page in HarmonyPages.children(of: parent) {
        result.append((page, depth))
        walk(page.id, depth + 1)
      }
    }
    walk(nil, 0)
    // Pages whose parent is gone still show, at the top.
    let shown = Set(result.map(\.page.id))
    result += HarmonyPages.all.filter { !shown.contains($0.id) }.map { ($0, 0) }
    return result
  }
}
