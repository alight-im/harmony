/// A page that breaks one of the rules every stored page keeps (docs/PAGES.md,
/// The typed form). Each case is one rule; its description names the rule
/// and, where there is one, the block.
public enum PageRuleViolation: Error, Sendable, Equatable, CustomStringConvertible {
  case untitled
  case titleTooLong
  case nestedTooDeep
  case repeatedBlockID(String)
  case tooManyBlocks
  case blockIDLength(String)
  case textTooLong(block: String, kind: PageBlockKind)
  case childrenNotHeld(block: String, kind: PageBlockKind)
  case checkedNonTodo(block: String, kind: PageBlockKind)
  case openNonToggle(block: String, kind: PageBlockKind)
  case textOnDivider(block: String, kind: PageBlockKind)
  case unnamedPageLink(block: String, kind: PageBlockKind)

  /// What is wrong, as a person or a model reads it.
  public var description: String {
    func name(_ id: String, _ kind: PageBlockKind) -> String { "block \"\(id)\" (\(kind.rawValue))" }
    switch self {
    case .untitled: return "a page needs a title"
    case .titleTooLong: return "a page title is at most \(PageRules.maximumTitleLength) characters"
    case .nestedTooDeep: return "blocks nest at most \(PageRules.maximumDepth) levels deep"
    case .repeatedBlockID(let id): return "block id \"\(id)\" is used more than once"
    case .tooManyBlocks: return "a page holds at most \(PageRules.maximumBlocks) blocks"
    case .blockIDLength(let id): return "block id \"\(id)\" must be 1 to \(PageRules.maximumBlockIDLength) characters"
    case .textTooLong(let id, let kind):
      return "\(name(id, kind)) has more than \(PageRules.maximumTextLength) characters of text"
    case .childrenNotHeld(let id, let kind): return "\(name(id, kind)) cannot hold child blocks"
    case .checkedNonTodo(let id, let kind): return "\(name(id, kind)) cannot be checked: only todo blocks can"
    case .openNonToggle(let id, let kind): return "\(name(id, kind)) cannot be open: only toggle blocks can"
    case .textOnDivider(let id, let kind): return "\(name(id, kind)) has no text"
    case .unnamedPageLink(let id, let kind): return "\(name(id, kind)) must name the page it links to"
    }
  }
}
