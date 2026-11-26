import HarmonyCore
import Testing

@testable import HarmonyWorker

/// Several instances share one queue: each command runs exactly once, on the
/// member it hashes to (docs/DATA.md, Worker).
@Suite("Reply distribution")
struct ReplyDistributionTests {
  static let members = ["a", "b"]

  /// Command ids, `count` for each member, that hash to that member.
  static func commandIDs(perMember count: Int, among members: [String] = members) -> [String: [String]] {
    var found: [String: [String]] = [:]
    var number = 0
    while members.contains(where: { found[$0, default: []].count < count }) {
      let id = "k\(number)"
      number += 1
      guard let home = CommandHome.member(for: id, among: members), found[home, default: []].count < count else { continue }
      found[home, default: []].append(id)
    }
    return found
  }

  @Test("with two live members every command runs once, on the member it hashes to")
  func exactlyOnce() async throws {
    let homes = Self.commandIDs(perMember: 3)
    let rig = try await WorkerRig(responses: [.stream(AnthropicWire.answer("Done"))])
    let owned = homes.flatMap { member, ids in ids.map { (member, $0) } }

    try await withWorkers(Self.members.map { rig.worker($0, members: Self.members) }) {
      for (index, (_, command)) in owned.enumerated() {
        let chat = try await rig.chat("c\(index)")
        try await chat.send(command: command, message: "m\(index)", text: "hi")
      }
      try await Eventually.until("every command to complete") {
        var completed = 0
        for (_, command) in owned {
          if try await rig.harness.find(CommandRecord.Key(owner: Chat.owner, command: command))?.state == .completed { completed += 1 }
        }
        return completed == owned.count
      }
    }

    for (index, (member, command)) in owned.enumerated() {
      let record = try #require(try await rig.harness.find(CommandRecord.Key(owner: Chat.owner, command: command)))
      #expect(record.instance == member, "\(command) ran on \(record.instance ?? "nobody"), not its home \(member)")
      let conversation = try #require(try await rig.harness.find(ConversationRecord.Key(owner: Chat.owner, conversation: "c\(index)")))
      #expect(conversation.runState == .idle)
    }
    #expect(await rig.provider.requests == owned.count)
    await rig.harness.close()
  }
}
