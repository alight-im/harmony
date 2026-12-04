import Foundation
import HarmonyCore
import KwiftDB

/// Arguments to `harmony-conversation-archive`.
public struct ConversationArchiveArguments: Codable, Sendable {
  public var owner: String
  public var conversation: String
  /// Optimistic concurrency guard: archival aborts if the conversation was
  /// updated after the snapshot was read.
  public var expectedUpdated: Int64
  public var coldBlob: ColdBlobRef

  public init(owner: String, conversation: String, expectedUpdated: Int64, coldBlob: ColdBlobRef) {
    self.owner = owner
    self.conversation = conversation
    self.expectedUpdated = expectedUpdated
    self.coldBlob = coldBlob
  }
}

/// Arguments to `harmony-conversation-hydrate`.
public struct ConversationHydrateArguments: Codable, Sendable {
  public var owner: String
  public var conversation: String
  /// Expected `coldBlob.sha256`; prevents stale hydrations or double writes.
  public var expectedSHA256: String
  public var messages: [MessageRecord]
  /// Current timestamp in ms since 1970, written to `conversation.updated`
  /// to reset the inactivity timer.
  public var now: Int64

  public init(
    owner: String,
    conversation: String,
    expectedSHA256: String,
    messages: [MessageRecord],
    now: Int64
  ) {
    self.owner = owner
    self.conversation = conversation
    self.expectedSHA256 = expectedSHA256
    self.messages = messages
    self.now = now
  }
}

/// Server-only mutations that transition a conversation between hot KwiftDB
/// storage and immutable cold blob storage.
enum ColdBlobWorkerMutations {
  /// Atomically marks `conversation` as cold and removes its `MessageRecord`
  /// rows from KwiftDB, provided it is still idle, hot, and unmodified since
  /// the snapshot was captured.
  static func archive(_ rows: HarmonyRows, _ arguments: ConversationArchiveArguments) async throws -> Bool {
    guard var conversation = try await rows.find(
      ConversationRecord.Key(owner: arguments.owner, conversation: arguments.conversation)
    ) else {
      return false
    }
    guard conversation.coldBlob == nil,
          conversation.runState == .idle,
          conversation.temporary == nil,
          conversation.updated == arguments.expectedUpdated
    else {
      return false
    }
    let messages = try await rows.all(
      MessageRecord.self,
      where: [.equals("owner", arguments.owner), .equals("conversation", arguments.conversation)]
    )
    guard messages.count == arguments.coldBlob.messageCount else {
      return false
    }
    for message in messages {
      try await rows.remove(
        MessageRecord.Key(owner: arguments.owner, conversation: arguments.conversation, message: message.message)
      )
    }
    conversation.coldBlob = arguments.coldBlob
    try await rows.save(conversation)
    return true
  }

  /// Atomically restores a cold conversation's messages into KwiftDB, clears
  /// `coldBlob`, and resets `updated` to `now` so the inactivity timer restarts.
  static func hydrate(_ rows: HarmonyRows, _ arguments: ConversationHydrateArguments) async throws -> Bool {
    guard var conversation = try await rows.find(
      ConversationRecord.Key(owner: arguments.owner, conversation: arguments.conversation)
    ) else {
      return false
    }
    guard let currentBlob = conversation.coldBlob,
          currentBlob.sha256 == arguments.expectedSHA256
    else {
      return false
    }
    for message in arguments.messages {
      try await rows.save(message)
    }
    conversation.coldBlob = nil
    conversation.updated = max(conversation.updated, arguments.now)
    try await rows.save(conversation)
    return true
  }
}
