import Foundation

/// The rules every stored page keeps, whoever writes it (docs/PAGES.md, The
/// typed form).
public enum PageRules {
  /// The most blocks a page holds, nested ones included.
  public static let maximumBlocks = 10_000
  /// How deep blocks nest: top-level blocks are depth 1.
  public static let maximumDepth = 8
  /// The most characters of text in one block.
  public static let maximumTextLength = 100_000
  /// The most characters in a title.
  public static let maximumTitleLength = 1_000
  /// The most characters in a block id.
  public static let maximumBlockIDLength = 64
  /// The most characters in a page id.
  public static let maximumPageIDLength = 128

  /// Checks a page's title and blocks.
  ///
  /// - Throws: ``PageRuleViolation`` for the first rule broken.
  public static func check(title: String, blocks: [PageBlock]) throws(PageRuleViolation) {
    let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { throw PageRuleViolation.untitled }
    guard title.count <= maximumTitleLength else {
      throw PageRuleViolation.titleTooLong
    }
    var seen = Set<String>()
    try check(blocks, depth: 1, seen: &seen)
  }

  private static func check(_ blocks: [PageBlock], depth: Int, seen: inout Set<String>) throws(PageRuleViolation) {
    guard depth <= maximumDepth else {
      throw PageRuleViolation.nestedTooDeep
    }
    for block in blocks {
      try check(block)
      guard seen.insert(block.id).inserted else {
        throw PageRuleViolation.repeatedBlockID(block.id)
      }
      guard seen.count <= maximumBlocks else {
        throw PageRuleViolation.tooManyBlocks
      }
      if let children = block.children { try check(children, depth: depth + 1, seen: &seen) }
    }
  }

  private static func check(_ block: PageBlock) throws(PageRuleViolation) {
    guard !block.id.isEmpty, block.id.count <= maximumBlockIDLength else {
      throw PageRuleViolation.blockIDLength(block.id)
    }
    guard block.text.count <= maximumTextLength else {
      throw PageRuleViolation.textTooLong(block: block.id, kind: block.kind)
    }
    if block.children != nil, !block.kind.holdsChildren {
      throw PageRuleViolation.childrenNotHeld(block: block.id, kind: block.kind)
    }
    if block.checked != nil, block.kind != .todo {
      throw PageRuleViolation.checkedNonTodo(block: block.id, kind: block.kind)
    }
    if block.open != nil, block.kind != .toggle {
      throw PageRuleViolation.openNonToggle(block: block.id, kind: block.kind)
    }
    if block.kind == .divider, !block.text.isEmpty {
      throw PageRuleViolation.textOnDivider(block: block.id, kind: block.kind)
    }
    if block.kind == .page, block.text.isEmpty || block.text.count > maximumPageIDLength {
      throw PageRuleViolation.unnamedPageLink(block: block.id, kind: block.kind)
    }
  }
}
