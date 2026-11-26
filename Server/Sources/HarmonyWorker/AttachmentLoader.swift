import Foundation
import HarmonyCore
import Logging

/// Reads the bytes of a user message's attachments from the file store for
/// the model. A file that cannot be read still reaches the model, as a note.
struct AttachmentLoader: Sendable {
  let store: (any FileStore)?
  let logger: Logger

  /// The largest file read whole into a prompt.
  static let maximumSize: Int64 = 50 * 1024 * 1024

  func load(_ attachments: [AttachmentRecord]) async -> [AgentAttachment] {
    var loaded: [AgentAttachment] = []
    for attachment in attachments {
      loaded.append(
        AgentAttachment(filename: attachment.filename, mimeType: attachment.mimeType, data: await bytes(of: attachment)))
    }
    return loaded
  }

  private func bytes(of attachment: AttachmentRecord) async -> Data? {
    guard let store, let location = attachment.location else { return nil }
    do {
      let key = try FileKey(location)
      guard let size = try await store.metadata(of: key)?.size, size <= Self.maximumSize else { return nil }
      var data = Data(capacity: Int(size))
      for try await chunk in try await store.get(key) { data.append(chunk) }
      return data
    } catch {
      logger.warning("attachment unreadable", metadata: ["file": "\(attachment.attachment)", "error": "\(error)"])
      return nil
    }
  }
}
