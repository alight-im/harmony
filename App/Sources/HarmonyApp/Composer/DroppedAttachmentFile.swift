import CoreTransferable
import Foundation
import UniformTypeIdentifiers

/// A file or image dropped on the composer (from Finder, Files, Photos or
/// another app), copied out of the drop's temporary location so it can be
/// read after the drop ends.
struct DroppedAttachmentFile: Transferable {
  /// The copy, in its own folder under the temporary directory.
  let url: URL

  static var transferRepresentation: some TransferRepresentation {
    FileRepresentation(importedContentType: .item) { received in
      let folder = URL.temporaryDirectory.appending(path: "harmony-drop-\(UUID().uuidString)", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let copy = folder.appending(path: received.file.lastPathComponent)
      try FileManager.default.copyItem(at: received.file, to: copy)
      return DroppedAttachmentFile(url: copy)
    }
  }

  /// Removes the copy and its folder once the attachment holds its bytes.
  func discard() throws {
    try FileManager.default.removeItem(at: url.deletingLastPathComponent())
  }
}
