import Foundation
import HarmonyClient
import HarmonyCore
import Logging
import Observation

/// The files waiting in one composer. Each new file is converted and
/// uploaded as soon as it is added (its thumbnail runs ``upload(_:through:)``),
/// so sending only waits for files that are already stored: the send button
/// stays off until ``isReady``.
@MainActor
@Observable
final class ComposerAttachments {
  private(set) var items: [PendingAttachment] = []
  /// Each new file's upload, by file id; a file without an entry has not
  /// started.
  private(set) var uploads: [String: AttachmentUploadState] = [:]
  /// Bumped on a retry, so the file's upload task starts again.
  private(set) var attempts: [String: Int] = [:]

  /// The longer side a photo is sent at.
  private static let photoPixels: CGFloat = 2048
  /// Picture types models take as they are.
  private static let modelImageTypes: Set<String> = ["image/jpeg", "image/png", "image/gif", "image/webp"]
  private static let logger = Logger(label: "harmony.composer.uploads")

  var isEmpty: Bool { items.isEmpty }

  /// Whether every file is stored, so a message can carry them all.
  var isReady: Bool {
    items.allSatisfy { item in
      guard item.stored == nil else { return true }
      if case .uploaded = uploads[item.id] { return true }
      return false
    }
  }

  /// The files with their uploads folded in: an uploaded file is carried as
  /// its stored record, as one picked from the Library is.
  var itemsForSending: [PendingAttachment] {
    items.map { item in
      guard item.stored == nil, case .uploaded(let record) = uploads[item.id] else { return item }
      var sent = item
      sent.stored = record
      return sent
    }
  }

  /// Converts and uploads the file `id` unless it is stored, uploading or
  /// gone. Runs for as long as the calling task, which the file's thumbnail
  /// owns: removing the file cancels its upload.
  func upload(_ id: String, through files: FileTransfer?) async {
    guard let item = items.first(where: { $0.id == id }), item.stored == nil else { return }
    switch uploads[id] {
    case .uploading, .uploaded: return
    case .failed, nil: break
    }
    uploads[id] = .uploading
    do {
      let record = try await Self.record(for: item, through: files)
      guard items.contains(where: { $0.id == id }) else { return }
      uploads[id] = .uploaded(record)
    } catch is CancellationError {
      // Removed, or the composer went away: it starts again if it comes back.
      uploads[id] = nil
    } catch {
      Self.logger.warning(
        "attachment upload failed",
        metadata: ["file": "\(id)", "filename": "\(item.filename)", "error": "\(error)"])
      uploads[id] = .failed(explain(error))
    }
  }

  /// Starts a failed upload again.
  func retry(_ id: String) {
    uploads[id] = nil
    attempts[id, default: 0] += 1
  }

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

  func remove(_ id: String) {
    items.removeAll { $0.id == id }
    uploads[id] = nil
    attempts[id] = nil
  }

  func removeAll() {
    items.removeAll()
    uploads.removeAll()
    attempts.removeAll()
  }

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
      records.append(try await record(for: attachment, through: files))
    }
    return records
  }

  /// The record of one file: its stored record, or the record of its bytes
  /// once converted and uploaded.
  ///
  /// - Throws: ``FileTransferError`` when the upload fails, or when there is
  ///   no server to upload to.
  static func record(for attachment: PendingAttachment, through files: FileTransfer?) async throws
    -> AttachmentRecord
  {
    if let stored = attachment.stored { return stored }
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
    return AttachmentRecord(
      attachment: attachment.id, kind: attachment.kind, filename: filename, mimeType: mimeType, size: data.count,
      location: location)
  }
}
