import Foundation
import HarmonyCore

/// What Ask AI attaches from a page (PAPER.md, Ask AI): the page as its XML
/// (docs/PAGES.md, The XML form), a text file named after its title.
enum PaperAskAI {
  static func attachment(for page: PageRecord) -> [PendingAttachment] {
    let name = page.title.replacingOccurrences(of: "/", with: "-").trimmingCharacters(in: .whitespacesAndNewlines)
    return [
      PendingAttachment(
        filename: "\(name.isEmpty ? "Untitled" : name).xml", mimeType: "text/xml", kind: .code,
        data: Data(PageXML.document(for: page).utf8))
    ]
  }
}
