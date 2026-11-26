import HarmonyPluginKit
import HarmonyPluginWire
import KwiftUI
import Testing

private struct PageTitles: View {
  var body: some View {
    VStack {
      ForEach(HarmonyPages.all, id: \.id) { Text($0.title) }
      Button("New") { HarmonyPages.create(title: "Fresh") }
    }
    .onAppear { HarmonyPages.watch() }
  }
}

@MainActor
@Suite("Pages")
struct PagesTests {
  private func texts(_ node: PluginNode) -> [String] {
    var found: [String] = []
    if case .text(let text) = node.kind { found.append(text.string) }
    return found + node.children.flatMap(texts)
  }

  private func handle(_ node: PluginNode, _ kind: PluginHandle.Kind) -> PluginHandle? {
    node.handle(kind) ?? node.children.lazy.compactMap { handle($0, kind) }.first
  }

  @Test func pagesFromTheHostShowAndANewPageGoesBack() throws {
    let runtime = PluginRuntime(PageTitles())
    guard case .tree(var tree) = runtime.receive(.start(PluginEnvironment(isDark: false, width: 390, height: 844))).first else {
      Issue.record("no tree")
      return
    }
    let appear = try #require(handle(tree, .appear))
    #expect(runtime.receive(.fire(handle: appear)).contains(.watchPages))

    for reply in runtime.receive(.pages([PluginPage(id: "a", title: "Inbox", order: 1)])) {
      if case .patch(let patch) = reply { tree.apply(patch) }
    }
    #expect(texts(tree).contains("Inbox"))

    let tap = try #require(handle(tree, .tap))
    let replies = runtime.receive(.fire(handle: tap))
    #expect(replies.contains { if case .savePage(let page) = $0 { page.title == "Fresh" && page.order == 2 } else { false } })
    for reply in replies { if case .patch(let patch) = reply { tree.apply(patch) } }
    #expect(texts(tree).contains("Fresh"))
  }
}
