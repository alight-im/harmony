import Foundation
import HarmonyCore
import KwiftDB
import Testing

@testable import HarmonyWorker

/// Workers on different members of a replicated group: every write runs on
/// the leader, whichever member the worker is on (docs/DATA.md, Worker).
@Suite("Replicated workers")
struct ReplicatedWorkerTests {
  static let owner = Value.text(Chat.owner)

  /// Calls a client mutation by name from server code, as the app would.
  static func call<Arguments: Encodable>(
    _ name: HarmonyMutationName, _ arguments: Arguments, on member: GroupMember
  ) async throws {
    _ = try await member.server.mutate(name.rawValue, arguments: try ValueEncoder().encode(arguments), as: owner)
  }

  @Test("two workers on two members of a group answer each command exactly once", .timeLimit(.minutes(2)))
  func eachCommandOnce() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "harmony-group-\(UUID().uuidString)")
    defer {
      do {
        try FileManager.default.removeItem(at: root)
      } catch {
        Issue.record("could not remove \(root.path): \(error)")
      }
    }
    let members = try await ReplicatedGroup.members(count: 2, root: root, functions: try ServerFunctions.make())
    let ids = members.map(\.id)
    let homes = ReplyDistributionTests.commandIDs(perMember: 2, among: ids)
    let owned = homes.flatMap { member, commands in commands.map { (member, $0) } }
    let provider = ScriptedProvider([.stream(AnthropicWire.answer("Done"))])

    try await withThrowingDiscardingTaskGroup { group in
      for member in members { group.addTask { await member.serve() } }
      defer { group.cancelAll() }
      try await ReplicatedGroup.awaitLeader(among: members)
      // A member starts out seeing only itself and would claim every command;
      // homes only agree once each member sees the whole group live.
      try await Eventually.until("every member to see the whole group live") {
        for member in members where await member.server.liveMembers.count != members.count { return false }
        return true
      }

      let workers = try members.map { member in
        let server = member.server
        return try RigWorker.make(
          member, provider: provider, members: { await server.liveMembers.map(\.id) })
      }
      try await withWorkers(workers) {
        for (index, (_, command)) in owned.enumerated() {
          try await Self.call(
            .send,
            SendMessage(
              command: command, conversation: "c\(index)", newConversation: NewConversation(title: "Chat"),
              message: "m\(index)", parent: nil, text: "hi", modelRoute: Chat.route, at: Chat.now()),
            on: members[index % members.count])
        }
        try await Eventually.until("every command to complete on every member") {
          for member in members {
            for (_, command) in owned {
              let state = try await WorkerReads.read(member.database) { rows in
                try await rows.find(CommandRecord.Key(owner: Chat.owner, command: command))?.state
              }
              if state != .completed { return false }
            }
          }
          return true
        }
      }
    }

    for member in members {
      for (index, (home, command)) in owned.enumerated() {
        let (record, replies, conversation) = try await WorkerReads.read(member.database) { rows in
          (
            try await rows.find(CommandRecord.Key(owner: Chat.owner, command: command)),
            try await rows.all(MessageRecord.self, where: [.equals("owner", Chat.owner), .equals("conversation", "c\(index)"), .equals("state", DeliveryState.sent)])
              .filter { $0.role == .assistant },
            try await rows.find(ConversationRecord.Key(owner: Chat.owner, conversation: "c\(index)"))
          )
        }
        #expect(record?.instance == home, "\(command) ran on \(record?.instance ?? "nobody"), not its home \(home)")
        #expect(replies.map(\.text) == ["Done"])
        #expect(conversation?.runState == .idle)
      }
    }
    #expect(await provider.requests == owned.count)
  }
}

/// Makes a worker for a group member.
enum RigWorker {
  static func make(
    _ member: GroupMember, provider: ScriptedProvider, members: @escaping @Sendable () async -> [String]
  ) throws -> ReplyWorker {
    let agent = try WorkerRig.agent(provider: provider, server: member.server, database: member.database)
    return WorkerRig.worker(member.id, server: member.server, database: member.database, agent: agent, members: members)
  }
}
