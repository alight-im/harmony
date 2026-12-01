import Foundation
import HarmonyPluginWire
import Testing

@Suite("Plugin wire")
struct PluginWireTests {
  private let font = PluginFont()
  private let black = PluginColor(red: 0, green: 0, blue: 0)

  private func text(_ key: PluginKey, _ string: String) -> PluginNode {
    PluginNode(key: key, kind: .text(PluginText(runs: [PluginTextRun(string: string, font: font, color: black)])))
  }

  private var tree: PluginNode {
    PluginNode(
      key: .index(0), kind: .vStack(alignment: .center, spacing: 8),
      children: [text(.id("a"), "A"), text(.id("b"), "B"), text(.id("c"), "C")])
  }

  @Test func patchesUpdateRemoveInsertAndReorderByKey() {
    var node = tree
    node.apply(
      PluginPatch(operations: [
        .update(path: [.index(0), .id("b")], node: text(.id("b"), "B2")),
        .remove(path: [.index(0), .id("a")]),
        .insert(parent: [.index(0)], index: 2, node: text(.id("d"), "D")),
        .reorder(parent: [.index(0)], keys: [.id("d"), .id("c"), .id("b")]),
      ]))
    #expect(node.children.map(\.key) == [.id("d"), .id("c"), .id("b")])
    guard case .text(let updated) = node.children[2].kind else {
      Issue.record("b is no longer text")
      return
    }
    #expect(updated.string == "B2")
  }

  @Test func anUpdateKeepsTheChildrenAndAnEmptyParentReplacesTheTree() {
    var node = tree
    node.apply(PluginPatch(operations: [.update(path: [.index(0)], node: PluginNode(key: .index(0), kind: .hStack(alignment: .top, spacing: nil)))]))
    #expect(node.children.count == 3)
    #expect(node.kind == .hStack(alignment: .top, spacing: nil))
    node.apply(PluginPatch(operations: [.insert(parent: [], index: 0, node: text(.index(0), "new"))]))
    #expect(node.children.isEmpty)
  }

  @Test func aPathThatNamesNoNodeIsSkipped() {
    var node = tree
    node.apply(PluginPatch(operations: [.remove(path: [.index(0), .id("missing"), .id("a")])]))
    #expect(node == tree)
  }

  @Test func aDiffAppliedToTheOldTreeGivesTheNewOne() {
    let old = tree
    var new = tree
    new.children.removeFirst()
    new.children.insert(text(.id("z"), "Z"), at: 1)
    new.children.swapAt(0, 2)
    new.children[1] = text(.id("z"), "Z2")
    new.kind = .vStack(alignment: .leading, spacing: 4)
    var patched = old
    patched.apply(old.patch(to: new))
    #expect(patched == new)
    #expect(old.patch(to: old).isEmpty)
  }

  @Test func aDiffWithANewRootKeyReplacesTheTree() {
    let new = text(.id("other"), "X")
    var patched = tree
    patched.apply(tree.patch(to: new))
    #expect(patched == new)
  }

  static let outbound: [PluginOutbound] = [
    .log("hello"),
    .watchPages,
    .savePage(PluginPage(id: "p", parent: nil, title: "Inbox", icon: "📥", blocks: [PluginPageBlock(id: "b", kind: "toggle", text: "More", open: true, children: [PluginPageBlock(id: "c", kind: "todo", checked: false)])], order: 1.5)),
    .deletePage(id: "p"),
    .pong(id: 7, payload: Data([1, 2, 3])),
    .patch(PluginPatch(operations: [.remove(path: [.index(0), .id("a")])], animation: .spring(response: 0.3, dampingFraction: 0.8))),
    .tree(PluginNode(key: .index(0), kind: .spacer(minLength: nil))),
    .tree(PluginNode(key: .index(0), kind: .vStack(alignment: .center, spacing: 8))),
    .tree(
      PluginNode(
        key: .index(0), kind: .text(PluginText(runs: [PluginTextRun(string: "A", font: PluginFont(), color: PluginColor(red: 0, green: 0, blue: 0))])))),
  ]

  @Test(arguments: outbound)
  func outboundMessagesRoundTripThroughKten(_ message: PluginOutbound) throws {
    #expect(try PluginCodec.decode(PluginOutbound.self, from: PluginCodec.encode(message)) == message)
  }

  @Test func inboundMessagesRoundTripThroughKten() throws {
    let messages: [PluginInbound] = [
      .write(handle: PluginHandle(kind: .write, id: 3), value: .string("hi")),
      .pages([PluginPage(id: "a", parent: "b", title: "A", order: 2)]),
    ]
    for inbound in messages {
      #expect(try PluginCodec.decode(PluginInbound.self, from: PluginCodec.encode(inbound)) == inbound)
    }
  }
}
