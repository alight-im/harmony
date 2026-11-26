import Foundation
import HarmonyCore

/// What the Library shows of a stored file, taken from its type and name.
extension FileRecord {
  /// Whether the file is a picture.
  var isImage: Bool { mimeType.hasPrefix("image/") }

  /// Whether the file is a PDF.
  var isPDF: Bool { mimeType.contains("pdf") }

  /// Whether the file is plain text the Library can show in full.
  var isText: Bool {
    if mimeType.hasPrefix("text/") { return true }
    let ext = (filename as NSString).pathExtension.lowercased()
    return ["txt", "md", "markdown", "csv", "log", "json", "yaml", "yml"].contains(ext)
  }

  /// The SF Symbol of a file card that has no picture.
  var libraryIcon: String {
    if isPDF { return "doc.richtext" }
    if isText { return "doc.text" }
    if isImage { return "photo" }
    return "doc"
  }

  /// The card's type label: `PDF`, the extension, or `File`.
  var typeLabel: String {
    if isPDF { return "PDF" }
    let ext = (filename as NSString).pathExtension.uppercased()
    return ext.isEmpty ? "File" : ext
  }
}
