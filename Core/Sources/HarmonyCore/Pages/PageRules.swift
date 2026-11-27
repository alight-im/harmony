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
    guard !trimmed.isEmpty else { throw PageRuleViolation("a page needs a title") }
    guard title.count <= maximumTitleLength else {
      throw PageRuleViolation("a page title is at most \(maximumTitleLength) characters")
    }
    var seen = Set<String>()
    try check(blocks, depth: 1, seen: &seen)
  }

  private static func check(_ blocks: [PageBlock], depth: Int, seen: inout Set<String>) throws(PageRuleViolation) {
    guard depth <= maximumDepth else {
      throw PageRuleViolation("blocks nest at most \(maximumDepth) levels deep")
    }
    for block in blocks {
      try check(block)
      guard seen.insert(block.id).inserted else {
        throw PageRuleViolation("block id \"\(block.id)\" is used more than once")
      }
      guard seen.count <= maximumBlocks else {
        throw PageRuleViolation("a page holds at most \(maximumBlocks) blocks")
      }
      if let children = block.children { try check(children, depth: depth + 1, seen: &seen) }
    }
  }

  private static func check(_ block: PageBlock) throws(PageRuleViolation) {
    guard !block.id.isEmpty, block.id.count <= maximumBlockIDLength else {
      throw PageRuleViolation("block id \"\(block.id)\" must be 1 to \(maximumBlockIDLength) characters")
    }
    let name = "block \"\(block.id)\" (\(block.kind.rawValue))"
    guard block.text.count <= maximumTextLength else {
      throw PageRuleViolation("\(name) has more than \(maximumTextLength) characters of text")
    }
    if block.children != nil, !block.kind.holdsChildren {
      throw PageRuleViolation("\(name) cannot hold child blocks")
    }
    if block.checked != nil, block.kind != .todo {
      throw PageRuleViolation("\(name) cannot be checked: only todo blocks can")
    }
    if block.open != nil, block.kind != .toggle {
      throw PageRuleViolation("\(name) cannot be open: only toggle blocks can")
    }
    if block.kind == .divider, !block.text.isEmpty {
      throw PageRuleViolation("\(name) has no text")
    }
    if block.kind == .page, block.text.isEmpty || block.text.count > maximumPageIDLength {
      throw PageRuleViolation("\(name) must name the page it links to")
    }
  }
}
