import Foundation
import HarmonyClient
import HarmonyCore
import Observation

/// The files waiting in one composer. Sending uploads the new ones and hands
/// the message their records.
@MainActor
@Observable
final class ComposerAttachments {
  private(set) var items: [PendingAttachment] = []

  /// The longer side a photo is sent at.
  private static let photoPixels: CGFloat = 2048
  /// Picture types models take as they are.
  private static let modelImageTypes: Set<String> = ["image/jpeg", "image/png", "image/gif", "image/webp"]

  var isEmpty: Bool { items.isEmpty }

  /// Adds files, skipping one already here.
  func add(_ new: [PendingAttachment]) {
    for attachment in new
    where !items.contains(where: { $0.id == attachment.id || ($0.filename == attachment.filename && $0.size == attachment.size) }) {
      items.append(attachment)
    }
  }

  /// Adds a photo's bytes and answers its id, so the add menu can land the
  /// photo on its thumbnail.
  @discardableResult
  func addPhoto(_ data: Data) -> String {
    let attachment = PendingAttachment(
      filename: "Photo-\(UUID().uuidString.prefix(8).lowercased()).jpg", mimeType: "image/jpeg", kind: .image, data: data)
    items.append(attachment)
    return attachment.id
  }

  func remove(_ id: String) { items.removeAll { $0.id == id } }

  func removeAll() { items.removeAll() }

  /// Puts files back, such as those of a send that failed, ahead of any
  /// added since.
  func restore(_ attachments: [PendingAttachment]) {
    let added = items
    items = []
    add(attachments + added)
  }

  /// Uploads every file of `attachments` not stored yet and answers the
  /// records the message carries, in order. Photos go as JPEG no larger
  /// than ``photoPixels``.
  ///
  /// - Throws: ``FileTransferError`` when an upload fails, or when there is
  ///   no server to upload to.
  static func records(for attachments: [PendingAttachment], through files: FileTransfer?) async throws
    -> [AttachmentRecord]
  {
    var records: [AttachmentRecord] = []
    for attachment in attachments {
      if let stored = attachment.stored {
        records.append(stored)
        continue
      }
      guard let files else { throw FileTransferError.status(0) }
      var data = attachment.data
      var filename = attachment.filename
      // A photo's label is a guess (a screenshot is PNG); its bytes are not.
      var mimeType = attachment.isImage ? ImageMediaType.detect(in: data) ?? attachment.mimeType : attachment.mimeType
      if attachment.isImage, !modelImageTypes.contains(mimeType) || data.count > 4_000_000,
        let jpeg = await AttachmentImageDecoder.jpeg(from: data, maxPixels: photoPixels)
      {
        data = jpeg
        mimeType = "image/jpeg"
        filename = (filename as NSString).deletingPathExtension + ".jpg"
      }
      let location = try await files.upload(data, file: attachment.id)
      records.append(
        AttachmentRecord(
          attachment: attachment.id, kind: attachment.kind, filename: filename, mimeType: mimeType, size: data.count,
          location: location))
    }
    return records
  }
}
