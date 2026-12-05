import AlightPaperKit
import Foundation

/// Turns the JSON text pages kept before migration 3 into typed blocks
/// (docs/PAGES.md, Migration 3). Reading that JSON is the one place pages
/// touch JSON: it is data written before pages were typed.
public enum LegacyPageBlocks {
  /// A converted page's blocks, and the V1 editor JSON to keep beside them.
  public struct Conversion: Sendable, Equatable {
    public var blocks: [PageBlock]
    /// The original text when it was V1's editor format; nil otherwise.
    public var legacy: String?
  }

  /// Why a page's JSON could not be converted.
  public enum Failure: Error, Sendable, CustomStringConvertible {
    /// The stored text is not JSON; `parser` is what the parser said.
    case invalidJSON(parser: String)
    /// The converted blocks break a page rule.
    case brokenRule(PageRuleViolation)

    public var description: String {
      switch self {
      case .invalidJSON(let parser): "blocks are not valid JSON: \(parser)"
      case .brokenRule(let violation): violation.description
      }
    }
  }

  /// Converts one page's `blocks` text.
  ///
  /// - Throws: ``Failure`` for text that is not JSON, or blocks that break a
  ///   page rule.
  public static func convert(_ text: String) throws -> Conversion {
    guard !text.allSatisfy(\.isWhitespace) else { return Conversion(blocks: [], legacy: nil) }
    let value: Any
    do {
      value = try JSONSerialization.jsonObject(with: Data(text.utf8), options: [.fragmentsAllowed])
    } catch {
      throw Failure.invalidJSON(parser: error.localizedDescription)
    }
    if let array = value as? [Any], let blocks = typedJSONBlocks(array) {
      return Conversion(blocks: blocks, legacy: nil)
    }
    let elements = value as? [Any] ?? [value]
    var blocks: [PageBlock] = []
    for element in elements {
      let paragraph = self.text(of: element)
      guard !paragraph.isEmpty else { continue }
      blocks.append(PageBlock(id: "v1-\(blocks.count + 1)", kind: .text, text: paragraph))
    }
    return Conversion(blocks: blocks, legacy: text)
  }

  /// The blocks of the typed JSON the pages' first App wrote, `{ "id", "type", "text", "checked"?,
  /// "open"?, "children"? }`, or nil when any element is not one. Fields a
  /// kind does not use are not carried.
  private static func typedJSONBlocks(_ array: [Any]) -> [PageBlock]? {
    var blocks: [PageBlock] = []
    for element in array {
      guard let object = element as? [String: Any], let id = object["id"] as? String,
            let type = object["type"] as? String, let kind = PageBlockKind(rawValue: type)
      else { return nil }
      var block = PageBlock(id: id, kind: kind, text: kind == .divider ? "" : object["text"] as? String ?? "")
      if kind == .todo { block.checked = (object["checked"] as? Bool).map(PageBlock.Flag.init) }
      if kind == .toggle { block.open = (object["open"] as? Bool).map(PageBlock.Flag.init) }
      if let children = object["children"] {
        guard let list = children as? [Any], let nested = typedJSONBlocks(list) else { return nil }
        if kind.holdsChildren, !nested.isEmpty { block.children = nested }
      }
      blocks.append(block)
    }
    return blocks
  }

  /// The text of a V1 editor element, as V1's editor showed it.
  private static func text(of value: Any) -> String {
    switch value {
    case let object as [String: Any]:
      if let string = object["text"] as? String { return string }
      return ["content", "children", "inlineContent", "runs"].compactMap { object[$0] }.map(text).joined()
    case let array as [Any]:
      return array.map(text).joined()
    default:
      return ""
    }
  }
}
