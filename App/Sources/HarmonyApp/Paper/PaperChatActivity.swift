import Foundation
import HarmonyClient
import HarmonyCore

/// Whether an agent in a conversation used the pages, and the page it last
/// touched (PAPER.md, Paper in chats), read from the messages' tool calls.
struct PaperChatActivity: Equatable, Sendable {
  /// The page the agent last read, created or updated; nil when it only
  /// listed pages or no page id could be told.
  var page: String?
  /// The last tool call that touched a page, so a later touch is told
  /// apart from the one the sheet already showed.
  var call: String

  /// The chat tools that use the pages (docs/PAGES.md, Operations).
  static let pageTools: Set<String> = ["page_list", "page_read", "page_create", "page_update"]
  /// The Work tools whose script may use `HSR.pages`.
  static let scriptTools: Set<String> = [TunnelTool.runScript.rawValue, TunnelTool.patchAndRunScript.rawValue]

  /// The activity in `messages`, or nil when no agent used the pages.
  /// - Parameter pages: The account's page ids, to recognise them in scripts.
  static func of(_ messages: [ChatMessage], pages: Set<String>) -> PaperChatActivity? {
    let touching = messages.lazy.filter { $0.role == .assistant }.flatMap(\.parts).filter(usesPages)
    guard let last = touching.last else { return nil }
    // The newest call that names a page says where the agent last was;
    // reading only back to it keeps long scripts from being searched twice.
    let page = touching.reversed().lazy.compactMap { page(namedBy: $0, pages: pages) }.first
    return PaperChatActivity(page: page, call: last.call)
  }

  /// Whether `part` used the pages.
  private static func usesPages(_ part: MessagePart) -> Bool {
    pageTools.contains(part.tool) || (scriptTools.contains(part.tool) && part.input.contains("HSR.pages"))
  }

  /// The page a call that used the pages named, if it named one.
  private static func page(namedBy part: MessagePart, pages: Set<String>) -> String? {
    switch part.tool {
    case "page_read":
      field("page", of: part) ?? quotedValue(after: "\"page\"", in: part.input)
    case "page_create":
      part.output.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { pages.contains($0) ? $0 : nil }
    case "page_update":
      rootID(in: field("xml", of: part) ?? part.input)
    case let tool where scriptTools.contains(tool):
      lastPageID(in: part.input, pages: pages)
    default:
      nil
    }
  }

  private static func field(_ name: String, of part: MessagePart) -> String? {
    part.fields?.first { $0.name == name }?.value
  }

  /// The `id` of the root `<page …>` element of a page's XML.
  private static func rootID(in xml: String) -> String? {
    guard let root = xml.range(of: "<page ") else { return nil }
    let element = xml[root.upperBound...].prefix { $0 != ">" }
    return quotedValue(after: " id=", in: " " + element)
  }

  /// The quoted text after `key` (and an optional colon) in `text`.
  private static func quotedValue(after key: String, in text: String) -> String? {
    guard let keyRange = text.range(of: key) else { return nil }
    let rest = text[keyRange.upperBound...].drop { $0 == ":" || $0 == " " || $0 == "=" }
    guard let quote = rest.first, quote == "\"" || quote == "'" else { return nil }
    let value = rest.dropFirst().prefix { $0 != quote }
    return value.isEmpty ? nil : String(value)
  }

  /// The account page id that appears last in a script.
  private static func lastPageID(in script: String, pages: Set<String>) -> String? {
    pages
      .compactMap { id in script.range(of: id, options: .backwards).map { (id, $0.lowerBound) } }
      .max { $0.1 < $1.1 }?.0
  }
}
