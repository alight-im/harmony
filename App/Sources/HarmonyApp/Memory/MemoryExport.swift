import CoreTransferable
import Foundation
import HarmonyCore
import UniformTypeIdentifiers

/// Harmony's memory as a zip of Markdown files, built when it is shared:
/// `profile.md`, one file per page under `pages/`, and, when asked for,
/// `history.md` with the edit trail.
struct MemoryExport: Transferable {
  var document: String
  var pages: [MemoryPageRecord]
  /// The edit trail, newest first, or nil to leave it out.
  var history: [MemoryHistoryRecord]?

  static var transferRepresentation: some TransferRepresentation {
    FileRepresentation(exportedContentType: .zip) { export in
      SentTransferredFile(try export.zip())
    }
    .suggestedFileName("Harmony Memory.zip")
  }

  /// Writes the files to a fresh folder and zips it, answering the zip's URL.
  func zip() throws -> URL {
    let files = FileManager.default
    let work = files.temporaryDirectory.appending(path: "memory-export-\(UUID().uuidString)", directoryHint: .isDirectory)
    let folder = work.appending(path: "Harmony Memory", directoryHint: .isDirectory)
    let pagesFolder = folder.appending(path: "pages", directoryHint: .isDirectory)
    try files.createDirectory(at: pagesFolder, withIntermediateDirectories: true)

    try Data(document.utf8).write(to: folder.appending(path: "profile.md"))
    for page in pages {
      var text = "# \(page.title)\n\n"
      if !page.summary.isEmpty { text += "> \(page.summary)\n\n" }
      text += page.content + "\n"
      try Data(text.utf8).write(to: pagesFolder.appending(path: "\(page.page).md"))
    }
    if let history {
      try Data(Self.markdown(history).utf8).write(to: folder.appending(path: "history.md"))
    }

    let zip = work.appending(path: "Harmony Memory.zip")
    var coordinated: NSError?
    var copied: (any Error)?
    // `.forUploading` hands back the folder zipped; the zip lives only for
    // the accessor, so it is copied out.
    NSFileCoordinator().coordinate(readingItemAt: folder, options: .forUploading, error: &coordinated) { zipped in
      do { try files.copyItem(at: zipped, to: zip) } catch { copied = error }
    }
    if let failure = coordinated ?? copied { throw failure }
    return zip
  }

  /// The edit trail as Markdown, newest first.
  private static func markdown(_ history: [MemoryHistoryRecord]) -> String {
    var text = "# Edit history\n"
    for entry in history {
      let when = Date(timeIntervalSince1970: Double(entry.at) / 1000).formatted(.iso8601)
      let subject = entry.kind == "page" ? "Page: \(entry.title ?? "")" : "Profile"
      text += "\n## \(when) · \(subject)\n\n\(entry.detail)\n"
      if let changes = entry.changes, !changes.isEmpty { text += "\n**Changes**\n\n\(changes)\n" }
      if let reason = entry.reason, !reason.isEmpty { text += "\n**Reason**\n\n\(reason)\n" }
    }
    return text
  }
}
