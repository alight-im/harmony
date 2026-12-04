import Crypto
import Foundation

/// Reference to an archived conversation's immutable cold-storage blob
/// (ACS Storage Vault or local `FileStore`).
///
/// While `ConversationRecord.coldBlob` is non-nil, the conversation's
/// `MessageRecord` rows are no longer kept in KwiftDB; clients read them
/// directly from the immutable blob without hydrating or resetting the
/// inactivity timer. Any interactive write hydrates the blob back into
/// KwiftDB, clears `coldBlob`, and resets `updated`.
public struct ColdBlobRef: Codable, Sendable, Equatable {
  /// Current snapshot format version.
  public static let currentVersion = 1

  /// Storage key under the cold-blob store (`cold/<owner>/<conversation>/<sha256>.bin`).
  public var key: String
  /// Lowercase hex SHA-256 digest of the encoded snapshot bytes.
  public var sha256: String
  /// Byte size of the encoded snapshot blob.
  public var size: Int64
  /// Number of `MessageRecord` rows stored in the snapshot.
  public var messageCount: Int
  /// When the conversation was archived to cold storage, in ms since 1970.
  public var archivedAt: Int64
  /// Snapshot format version.
  public var version: Int

  public init(
    key: String,
    sha256: String,
    size: Int64,
    messageCount: Int,
    archivedAt: Int64,
    version: Int = Self.currentVersion
  ) {
    self.key = key
    self.sha256 = sha256
    self.size = size
    self.messageCount = messageCount
    self.archivedAt = archivedAt
    self.version = version
  }

  /// Canonical content-addressed storage key for a conversation snapshot.
  public static func blobKey(owner: String, conversation: String, sha256: String) -> String {
    "cold/\(owner)/\(conversation)/\(sha256).bin"
  }
}

/// Errors thrown while encoding, verifying, or decoding a cold-storage blob.
public enum ColdBlobError: Error, Sendable, Equatable, CustomStringConvertible {
  case checksumMismatch(expected: String, actual: String)
  case unsupportedVersion(Int)
  case conversationMismatch(expected: String, actual: String)
  case ownerMismatch(expected: String, actual: String)

  public var description: String {
    switch self {
    case .checksumMismatch(let expected, let actual):
      "cold blob SHA-256 mismatch (expected \(expected), got \(actual))"
    case .unsupportedVersion(let version):
      "unsupported cold blob version \(version)"
    case .conversationMismatch(let expected, let actual):
      "cold blob conversation mismatch (expected \(expected), got \(actual))"
    case .ownerMismatch(let expected, let actual):
      "cold blob owner mismatch (expected \(expected), got \(actual))"
    }
  }
}

/// Immutable binary snapshot of a conversation's messages archived out of
/// KwiftDB into cold blob storage.
///
/// Encoded as a binary PropertyList (no JSON outside the AI provider boundary)
/// and verified by SHA-256 on every read and hydration.
public struct ConversationColdSnapshot: Codable, Sendable, Equatable {
  public var version: Int
  public var owner: String
  public var conversation: String
  public var archivedAt: Int64
  public var messages: [MessageRecord]

  public init(
    owner: String,
    conversation: String,
    archivedAt: Int64,
    messages: [MessageRecord],
    version: Int = ColdBlobRef.currentVersion
  ) {
    self.version = version
    self.owner = owner
    self.conversation = conversation
    self.archivedAt = archivedAt
    self.messages = messages
  }

  /// Encodes the snapshot into binary plist bytes and returns the bytes with
  /// their lowercase hex SHA-256 digest and a matching ``ColdBlobRef``.
  public func encode() throws -> (data: Data, ref: ColdBlobRef) {
    let encoder = PropertyListEncoder()
    encoder.outputFormat = .binary
    let data = try encoder.encode(self)
    let digest = Self.sha256Hex(of: data)
    let key = ColdBlobRef.blobKey(owner: owner, conversation: conversation, sha256: digest)
    let ref = ColdBlobRef(
      key: key,
      sha256: digest,
      size: Int64(data.count),
      messageCount: messages.count,
      archivedAt: archivedAt,
      version: version
    )
    return (data, ref)
  }

  /// Verifies `data` against `expectedSHA256` and decodes the snapshot.
  public static func decode(
    _ data: Data,
    expectedSHA256: String,
    expectedOwner: String? = nil,
    expectedConversation: String? = nil
  ) throws -> ConversationColdSnapshot {
    let actual = sha256Hex(of: data)
    guard actual == expectedSHA256.lowercased() else {
      throw ColdBlobError.checksumMismatch(expected: expectedSHA256.lowercased(), actual: actual)
    }
    let decoder = PropertyListDecoder()
    let snapshot = try decoder.decode(ConversationColdSnapshot.self, from: data)
    guard snapshot.version == ColdBlobRef.currentVersion else {
      throw ColdBlobError.unsupportedVersion(snapshot.version)
    }
    if let expectedOwner, snapshot.owner != expectedOwner {
      throw ColdBlobError.ownerMismatch(expected: expectedOwner, actual: snapshot.owner)
    }
    if let expectedConversation, snapshot.conversation != expectedConversation {
      throw ColdBlobError.conversationMismatch(expected: expectedConversation, actual: snapshot.conversation)
    }
    return snapshot
  }

  /// Lowercase hex SHA-256 digest of `data`.
  public static func sha256Hex(of data: Data) -> String {
    SHA256.hash(data: data).map { byte in
      let hex = String(byte, radix: 16)
      return hex.count == 1 ? "0" + hex : hex
    }.joined()
  }
}
