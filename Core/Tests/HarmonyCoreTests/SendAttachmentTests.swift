import Foundation
import HarmonyCore
import KwiftDB
import Testing

/// `harmony-send` lists a message's stored attachments in the Library and
/// refuses a location that is not the sender's.
@Suite("Sending attachments")
struct SendAttachmentTests {
  static let at: Int64 = 1_763_000_000_000

  @Test("a stored attachment gets a files row once", .timeLimit(.minutes(1)))
  func filesRow() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    let key = try FileKey.file(owner: "ada", file: "f1").text
    let photo = AttachmentRecord(
      attachment: "f1", kind: .image, filename: "cat.jpg", mimeType: "image/jpeg", size: 42, location: key)
    let unstored = AttachmentRecord(attachment: "f2", kind: .file, filename: "gone.txt", mimeType: "text/plain", size: 3)
    let send = try await replica.mutate(
      name: HarmonyMutationName.send.rawValue,
      arguments: try ValueEncoder().encode(
        SendMessage(
          command: "k1", conversation: "c1", newConversation: NewConversation(title: "Hello"),
          message: "m1", parent: nil, text: "", attachments: [photo, unstored], at: Self.at)))
    let events = try await harness.sync(replica)
    #expect(SyncHarness.outcome(send, in: events) == .value(.text("m1")))

    let (stored, missing) = try await harness.server.change { run in
      let rows = HarmonyRows(run)
      return (
        try await rows.find(FileRecord.Key(owner: "ada", file: "f1")),
        try await rows.find(FileRecord.Key(owner: "ada", file: "f2"))
      )
    }
    #expect(missing == nil)
    let row = try #require(stored)
    #expect(row.location == key)
    #expect(row.conversation == "c1")
    #expect(row.message == "m1")
    #expect(row.size == 42)
    await harness.close()
  }

  @Test("a location under another account is refused", .timeLimit(.minutes(1)))
  func foreignLocation() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    let theirs = AttachmentRecord(
      attachment: "f1", kind: .file, filename: "x.txt", mimeType: "text/plain", size: 1,
      location: try FileKey.file(owner: "bob", file: "f1").text)
    let send = try await replica.mutate(
      name: HarmonyMutationName.send.rawValue,
      arguments: try ValueEncoder().encode(
        SendMessage(
          command: "k1", conversation: "c1", newConversation: NewConversation(title: "Hello"),
          message: "m1", parent: nil, text: "hi", attachments: [theirs], at: Self.at)))
    let events = try await harness.sync(replica)
    #expect(SyncHarness.outcome(send, in: events) == .failure("attachment location is not the caller's"))
    await harness.close()
  }
}
