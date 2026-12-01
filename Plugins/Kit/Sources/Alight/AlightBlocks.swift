import Foundation
import HarmonyPluginKit

/// Reads the text out of the editor's block JSON, one paragraph per top-level block.
enum AlightBlocks {
  static func paragraphs(_ json: String) -> [String] {
    guard let data = json.data(using: .utf8) else { return [] }
    let value: Any
    do {
      value = try JSONSerialization.jsonObject(with: data)
    } catch {
      HarmonyPlugin.log("A page's blocks are not valid JSON, so it shows no text: \(error)")
      return []
    }
    let blocks = value as? [Any] ?? [value]
    return blocks.map(text).filter { !$0.isEmpty }
  }

  private static func text(_ value: Any) -> String {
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
