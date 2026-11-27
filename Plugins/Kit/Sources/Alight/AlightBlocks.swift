import HarmonyPluginWire

/// The text of a page's typed blocks, one paragraph per block with text, in
/// reading order (nested blocks after their parent).
enum AlightBlocks {
  static func paragraphs(_ blocks: [PluginPageBlock]) -> [String] {
    blocks.flatMap { block -> [String] in
      let own = block.kind == "page" || block.kind == "divider" || block.text.isEmpty ? [] : [block.text]
      return own + paragraphs(block.children ?? [])
    }
  }
}
