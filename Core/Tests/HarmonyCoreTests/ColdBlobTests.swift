import Foundation
import HarmonyCore
import KwiftDB
import Testing

@Suite("Cold blob snapshots and mutation guards")
struct ColdBlobTests {
  static let at: Int64 = 1_763_000_000_000

  @Test("snapshot encodes as binary plist, verifies SHA-256, and rejects tampering")
  func snapshotRoundTripAndIntegrity() throws {
    let messages = [
      MessageRecord(
        owner: "ada", conversation: "c1", message: "m1", parent: nil,
        role: .user, text: "hello cold storage", state: .sent, created: Self.at, updated: Self.at
      ),
      MessageRecord(
        owner: "ada", conversation: "c1", message: "m2", parent: "m1",
        role: .assistant, text: "archived cleanly", state: .sent, created: Self.at + 1000, updated: Self.at + 1000
      ),
    ]
    let snapshot = ConversationColdSnapshot(
      owner: "ada", conversation: "c1", archivedAt: Self.at + 5000, messages: messages
    )
    let (data, ref) = try snapshot.encode()
    #expect(ref.messageCount == 2)
    #expect(ref.size == Int64(data.count))
    #expect(ref.key == "cold/ada/c1/\(ref.sha256).bin")

    let decoded = try ConversationColdSnapshot.decode(
      data, expectedSHA256: ref.sha256, expectedOwner: "ada", expectedConversation: "c1"
    )
    #expect(decoded == snapshot)

    var tampered = data
    tampered[0] ^= 0xFF
    #expect(throws: ColdBlobError.self) {
      _ = try ConversationColdSnapshot.decode(tampered, expectedSHA256: ref.sha256)
    }

    #expect(throws: ColdBlobError.conversationMismatch(expected: "c2", actual: "c1")) {
      _ = try ConversationColdSnapshot.decode(data, expectedSHA256: ref.sha256, expectedConversation: "c2")
    }
  }

  @Test("sending to an unhydrated cold conversation is refused", .timeLimit(.minutes(1)))
  func sendRefusedWhileCold() async throws {
    let harness = try await SyncHarness()
    let coldRef = ColdBlobRef(
      key: "cold/ada/c1/deadbeef.bin", sha256: "deadbeef", size: 128, messageCount: 2, archivedAt: Self.at
    )
    try await harness.server.change { run in
      var conv = ConversationRecord(owner: "ada", conversation: "c1", title: "Old chat", created: Self.at, updated: Self.at)
      conv.coldBlob = coldRef
      try await HarmonyRows(run).save(conv)
    }
    let replica = try await harness.replica("ada")
    let number = try await replica.mutate(
      name: HarmonyMutationName.send.rawValue,
      arguments: try ValueEncoder().encode(
        SendMessage(command: "k1", conversation: "c1", message: "m3", parent: nil, text: "hi", at: Self.at + 10_000)
      )
    )
    var outcome: SyncMutationOutcome?
    for case .done(let done, let result) in try await harness.sync(replica) where done == number {
      outcome = result
    }
    guard case .failure(let reason)? = outcome else {
      Issue.record("expected refusal, got \(String(describing: outcome))")
      await harness.close()
      return
    }
    #expect(reason.contains("archived in cold storage"))
    await harness.close()
  }
}
