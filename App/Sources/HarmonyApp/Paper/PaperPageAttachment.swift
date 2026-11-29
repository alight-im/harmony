import HarmonyClient
import Foundation
import HarmonyCore

/// A page attached to a chat message (PAPER.md, Ask AI): the page as its
/// XML (docs/PAGES.md, The XML form), so the model reads it as text, under a
/// media type that names the page, so the app shows it as a link card to
/// the page (``PaperPageCard``) and never as a file.
///
/// The type is `application/vnd.harmony.page+xml; page=<page id>`; the
/// server treats it like any text attachment.
enum PaperPageAttachment {
  /// The media type without its parameter.
  static let mediaType = "application/vnd.harmony.page+xml"

  /// The attachment for `page` as it is now, named after its title.
  static func attachment(for page: PageRecord) -> PendingAttachment {
    let name = page.title.replacingOccurrences(of: "/", with: "-").trimmingCharacters(in: .whitespacesAndNewlines)
    return PendingAttachment(
      filename: "\(name.isEmpty ? "Untitled" : name).xml", mimeType: "\(mediaType); page=\(page.page)", kind: .file,
      data: Data(PageXML.document(for: page).utf8))
  }

  /// The page id a page attachment's media type names; nil for any other
  /// attachment.
  static func page(inMimeType mimeType: String) -> String? {
    let parts = mimeType.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
    guard parts.first?.lowercased() == mediaType else { return nil }
    let parameter = parts.dropFirst().first { $0.lowercased().hasPrefix("page=") }
    return parameter.map { String($0.dropFirst("page=".count)) }.flatMap { $0.isEmpty ? nil : $0 }
  }

  /// The page title an attachment's file name carries.
  static func title(inFilename filename: String) -> String {
    filename.hasSuffix(".xml") ? String(filename.dropLast(4)) : filename
  }
}

extension PendingAttachment {
  /// The page this attaches, for a page attachment.
  var paperPage: String? { PaperPageAttachment.page(inMimeType: mimeType) }
}

extension AttachmentRecord {
  /// The page this attaches, for a page attachment.
  var paperPage: String? { PaperPageAttachment.page(inMimeType: mimeType) }
}
