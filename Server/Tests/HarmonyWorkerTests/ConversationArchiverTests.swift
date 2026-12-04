import Foundation
import HarmonyCore
import KwiftDB
import Testing

@testable import HarmonyWorker

@Suite("Conversation cold-blob archival and hydration")
struct ConversationArchiverTests {
  static let t0: Int64 = 1_763_000_000_000
  static let sevenDaysMs: Int64 = 7 * 86_400 * 1_000

  private actor MemoryColdBlobStore: ColdBlobStore {
    private var blobs: [String: Data] = [:]

    func put(_ data: Data, key: String) async throws {
      blobs[key] = data
    }

    func get(_ key: String) async throws -> Data {
      guard let data = blobs[key] else { throw ColdBlobStoreError.notFound(key) }
      return data
    }

    func delete(_ key: String) async throws {
      blobs.removeValue(forKey: key)
    }

    func count() -> Int { blobs.count }
  }

  @Test("idle conversation archives to immutable cold blob, stays cold on read, and hydrates with timer reset", .timeLimit(.minutes(1)))
  func fullColdLifecycle() async throws {
    let harness = try await SyncHarness()
    let store = MemoryColdBlobStore()
    let archiver = ConversationArchiver(server: harness.server, database: harness.database, store: store)

    // Seed an idle conversation with 2 messages at t0.
    let m1 = MessageRecord(
      owner: Chat.owner, conversation: "c-old", message: "m1", parent: nil,
      role: .user, text: "first question", state: .sent, created: Self.t0, updated: Self.t0
    )
    let m2 = MessageRecord(
      owner: Chat.owner, conversation: "c-old", message: "m2", parent: "m1",
      role: .assistant, text: "first answer", state: .sent, created: Self.t0 + 1000, updated: Self.t0 + 1000
    )
    let recent = ConversationRecord(
      owner: Chat.owner, conversation: "c-hot", title: "Hot chat",
      created: Self.t0 + Self.sevenDaysMs, updated: Self.t0 + Self.sevenDaysMs
    )
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      try await rows.save(ConversationRecord(
        owner: Chat.owner, conversation: "c-old", title: "Old chat",
        activeLeaf: "m2", created: Self.t0, updated: Self.t0 + 1000
      ))
      try await rows.save(m1)
      try await rows.save(m2)
      try await rows.save(recent)
    }

    // 1. Archive idle conversations after 7 days + 1s.
    let archiveTime = Self.t0 + Self.sevenDaysMs + 10_000
    let archivedCount = try await archiver.archiveIdle(now: archiveTime, idleAfterMs: Self.sevenDaysMs)
    #expect(archivedCount == 1)
    #expect(await store.count() == 1)

    // Hot conversation stayed hot; old conversation moved to cold with 0 KwiftDB message rows.
    let coldConv = try await harness.find(ConversationRecord.Key(owner: Chat.owner, conversation: "c-old"))
    let hotConv = try await harness.find(ConversationRecord.Key(owner: Chat.owner, conversation: "c-hot"))
    #expect(hotConv?.coldBlob == nil)
    let coldBlob = try #require(coldConv?.coldBlob)
    #expect(coldBlob.messageCount == 2)
    #expect(coldConv?.updated == Self.t0 + 1000)

    let dbMessagesWhileCold = try await WorkerReads.read(harness.database) { rows in
      try await rows.all(
        MessageRecord.self,
        where: [.equals("owner", Chat.owner), .equals("conversation", "c-old")]
      )
    }
    #expect(dbMessagesWhileCold.isEmpty)

    // 2. Cold read returns full snapshot without hydrating or resetting updated timestamp.
    let rawBytes = try await archiver.readColdBlob(owner: Chat.owner, conversation: "c-old", sha256: coldBlob.sha256)
    let snapshot = try ConversationColdSnapshot.decode(
      rawBytes, expectedSHA256: coldBlob.sha256, expectedOwner: Chat.owner, expectedConversation: "c-old"
    )
    #expect(snapshot.messages.map(\.message) == ["m1", "m2"])
    let stillCold = try await harness.find(ConversationRecord.Key(owner: Chat.owner, conversation: "c-old"))
    #expect(stillCold?.coldBlob == coldBlob)
    #expect(stillCold?.updated == Self.t0 + 1000)

    // 3. Interactive write triggers hydration: messages return to KwiftDB, coldBlob clears, timer resets.
    let hydrateTime = archiveTime + 60_000
    let didHydrate = try await archiver.hydrate(owner: Chat.owner, conversation: "c-old", now: hydrateTime)
    #expect(didHydrate == true)
    // Second hydrate is an idempotent no-op.
    let secondHydrate = try await archiver.hydrate(owner: Chat.owner, conversation: "c-old", now: hydrateTime + 1000)
    #expect(secondHydrate == false)

    let hydratedConv = try await harness.find(ConversationRecord.Key(owner: Chat.owner, conversation: "c-old"))
    #expect(hydratedConv?.coldBlob == nil)
    #expect(hydratedConv?.updated == hydrateTime)

    let restoredMessages = try await WorkerReads.read(harness.database) { rows in
      try await rows.all(
        MessageRecord.self,
        where: [.equals("owner", Chat.owner), .equals("conversation", "c-old")],
        orderedBy: [Order(column: "created")]
      )
    }
    #expect(restoredMessages.map(\.message) == ["m1", "m2"])
    #expect(restoredMessages.map(\.text) == ["first question", "first answer"])

    await harness.close()
  }
}
