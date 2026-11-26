import Foundation
import HarmonyPluginKit
import HarmonyPluginWire
import KwiftUI
import Testing

private struct Counter: View {
  @State private var count = 0
  @State private var name = ""

  var body: some View {
    VStack(spacing: 8) {
      Text("Count \(count)")
      Button("Add") { count += 1 }
      TextField("Name", text: $name)
      Text("Name \(name)")
    }
  }
}

@MainActor
@Suite("Plugin runtime")
struct PluginRuntimeTests {
  private func start(_ runtime: PluginRuntime<Counter>) throws -> PluginNode {
    let replies = runtime.receive(.start(PluginEnvironment(isDark: false, width: 390, height: 844)))
    guard case .tree(let tree) = try #require(replies.first) else {
      Issue.record("start did not answer with a tree")
      throw CancellationError()
    }
    return tree
  }

  private func strings(_ node: PluginNode) -> [String] {
    var found: [String] = []
    if case .text(let text) = node.kind { found.append(text.string) }
    if case .control(.textField(let text, _, _)) = node.kind { found.append("field:" + text) }
    return found + node.children.flatMap(strings)
  }

  private func handles(_ node: PluginNode, _ kind: PluginHandle.Kind) -> [PluginHandle] {
    node.handles.filter { $0.kind == kind } + node.children.flatMap { handles($0, kind) }
  }

  @Test func startSendsTheResolvedTree() throws {
    let tree = try start(PluginRuntime(Counter()))
    #expect(strings(tree).contains("Count 0"))
    #expect(strings(tree).contains("Add"))
    #expect(strings(tree).contains("field:"))
    #expect(tree.contains(where: { if case .control(.textField(_, "Name", _)) = $0.kind { true } else { false } }))
  }

  @Test func aTapPatchesTheTreeTheHostHolds() throws {
    let runtime = PluginRuntime(Counter())
    var tree = try start(runtime)
    let tap = try #require(handles(tree, .tap).first)
    let replies = runtime.receive(.fire(handle: tap))
    guard case .patch(let patch) = try #require(replies.first) else {
      Issue.record("a tap did not answer with a patch")
      return
    }
    tree.apply(patch)
    #expect(strings(tree).contains("Count 1"))
  }

  @Test func aWriteReachesTheBinding() throws {
    let runtime = PluginRuntime(Counter())
    var tree = try start(runtime)
    let write = try #require(handles(tree, .write).first)
    for reply in runtime.receive(.write(handle: write, value: .string("Ada"))) {
      if case .patch(let patch) = reply { tree.apply(patch) }
    }
    #expect(strings(tree).contains("Name Ada"))
  }

  @Test func aPingAnswersWithTheBytesAsked() throws {
    let replies = PluginRuntime(Counter()).receive(.ping(id: 4, payload: Data(count: 10), replyBytes: 32))
    #expect(replies == [.pong(id: 4, payload: Data(count: 32))])
  }
}

extension PluginNode {
  fileprivate func contains(where match: (PluginNode) -> Bool) -> Bool {
    match(self) || children.contains { $0.contains(where: match) }
  }
}
