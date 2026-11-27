import HarmonyCore
import HarmonyPluginWire

/// Why an App's UI sent a block Harmony cannot store.
struct UnknownPageBlockKind: Error, CustomStringConvertible {
  var kind: String
  var block: String

  var description: String { "block \"\(block)\" has the kind \"\(kind)\", which pages do not have (docs/PAGES.md)" }
}

extension PluginPageBlock {
  /// The wire's copy of a stored block.
  init(_ block: PageBlock) {
    self.init(
      id: block.id, kind: block.kind.rawValue, text: block.text, checked: block.checked, open: block.open,
      children: block.children?.map(PluginPageBlock.init))
  }
}

extension PageBlock {
  /// The block an App's UI sent, typed.
  ///
  /// - Throws: ``UnknownPageBlockKind`` for a kind pages do not have.
  init(plugin block: PluginPageBlock) throws {
    guard let kind = PageBlockKind(rawValue: block.kind) else {
      throw UnknownPageBlockKind(kind: block.kind, block: block.id)
    }
    self.init(
      id: block.id, kind: kind, text: block.text, checked: block.checked, open: block.open,
      children: try block.children?.map(PageBlock.init(plugin:)))
  }
}
