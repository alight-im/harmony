import Foundation
import HarmonyCore
import KwiftDB
import Logging

/// Archives idle conversations out of KwiftDB into immutable cold blobs and
/// hydrates them back into KwiftDB on demand when an interactive write arrives.
public actor ConversationArchiver {
  private let server: SyncServer
  private let database: Database
  private let store: any ColdBlobStore
  private let logger: Logger

  public init(
    server: SyncServer,
    database: Database,
    store: any ColdBlobStore,
    logger: Logger = Logger(label: "harmony.cold-archive")
  ) {
    self.server = server
    self.database = database
    self.store = store
    self.logger = logger
  }

  /// Archives up to `limit` idle, hot conversations whose `updated` timestamp
  /// is at least `idleAfterMs` older than `now`.
  ///
  /// - Returns: The number of conversations archived in this pass.
  @discardableResult
  public func archiveIdle(now: Int64, idleAfterMs: Int64, limit: Int = 50) async throws -> Int {
    guard idleAfterMs > 0, limit > 0 else { return 0 }
    let cutoff = now - idleAfterMs
    let candidates = try await WorkerReads.read(database) { rows in
      try await rows.all(
        ConversationRecord.self,
        where: [.equals("runState", RunState.idle)]
      ).filter { conversation in
        conversation.coldBlob == nil
          && conversation.temporary == nil && conversation.botID == nil
          && conversation.updated <= cutoff
      }
      .sorted { $0.updated < $1.updated }
      .prefix(limit)
      .map { $0 }
    }

    var archived = 0
    for conversation in candidates {
      if try await archive(conversation, now: now) {
        archived += 1
      }
    }
    return archived
  }

  /// Archives a single hot conversation into cold storage.
  ///
  /// - Returns: `true` if the conversation transitioned from hot to cold.
  @discardableResult
  public func archive(owner: String, conversation id: String, now: Int64) async throws -> Bool {
    guard let record = try await WorkerReads.read(database, { rows in
      try await rows.find(ConversationRecord.Key(owner: owner, conversation: id))
    }) else {
      return false
    }
    return try await archive(record, now: now)
  }

  private func archive(_ conversation: ConversationRecord, now: Int64) async throws -> Bool {
    guard conversation.coldBlob == nil,
          conversation.runState == .idle,
          conversation.temporary == nil && conversation.botID == nil
    else {
      return false
    }
    let messages = try await WorkerReads.read(database) { rows in
      try await rows.all(
        MessageRecord.self,
        where: [.equals("owner", conversation.owner), .equals("conversation", conversation.conversation)],
        orderedBy: [Order(column: "created")]
      )
    }
    let snapshot = ConversationColdSnapshot(
      owner: conversation.owner,
      conversation: conversation.conversation,
      archivedAt: now,
      messages: messages
    )
    let (data, ref) = try snapshot.encode()
    try await store.put(data, key: ref.key)
    let committed = try await server.call(
      .conversationArchive,
      ConversationArchiveArguments(
        owner: conversation.owner,
        conversation: conversation.conversation,
        expectedUpdated: conversation.updated,
        coldBlob: ref
      ),
      answer: Bool.self
    )
    if committed {
      logger.info("archived conversation to cold blob", metadata: [
        "conversation": "\(conversation.conversation)",
        "messages": "\(ref.messageCount)",
        "bytes": "\(ref.size)",
        "sha256": "\(ref.sha256.prefix(12))",
      ])
    }
    return committed
  }

  /// Reads the immutable cold blob bytes for `owner`'s `conversation` without
  /// hydrating it or resetting its inactivity timer.
  public func readColdBlob(owner: String, conversation id: String, sha256: String) async throws -> Data {
    guard let record = try await WorkerReads.read(database, { rows in
      try await rows.find(ConversationRecord.Key(owner: owner, conversation: id))
    }),
      let coldBlob = record.coldBlob,
      coldBlob.sha256 == sha256.lowercased()
    else {
      throw ColdBlobStoreError.notFound("\(owner)/\(id)/\(sha256)")
    }
    return try await store.get(coldBlob.key)
  }

  /// Hydrates a cold conversation back into KwiftDB as a standard hot object
  /// and resets its `updated` timestamp to `now`.
  ///
  /// Idempotent: returns `false` if the conversation is already hot.
  @discardableResult
  public func hydrate(owner: String, conversation id: String, now: Int64) async throws -> Bool {
    guard let record = try await WorkerReads.read(database, { rows in
      try await rows.find(ConversationRecord.Key(owner: owner, conversation: id))
    }),
      let coldBlob = record.coldBlob
    else {
      return false
    }
    let data = try await store.get(coldBlob.key)
    let snapshot = try ConversationColdSnapshot.decode(
      data,
      expectedSHA256: coldBlob.sha256,
      expectedOwner: owner,
      expectedConversation: id
    )
    let hydrated = try await server.call(
      .conversationHydrate,
      ConversationHydrateArguments(
        owner: owner,
        conversation: id,
        expectedSHA256: coldBlob.sha256,
        messages: snapshot.messages,
        now: now
      ),
      answer: Bool.self
    )
    if hydrated {
      logger.info("hydrated cold conversation into KwiftDB", metadata: [
        "conversation": "\(id)",
        "messages": "\(snapshot.messages.count)",
        "sha256": "\(coldBlob.sha256.prefix(12))",
      ])
    }
    return hydrated
  }
}
