import Foundation
import HarmonyCore
import KwiftDB
import Testing

@testable import HarmonyWorker

/// Worker mutations belong to the server: no client can call them.
@Suite("Worker mutation access")
struct WorkerAccessTests {
  static let name = ServerMutationName.replyClaim.rawValue

  static func claim() throws -> Value {
    try ValueEncoder().encode(ReplyClaim(owner: Chat.owner, command: "k1", reply: "stolen", instance: "client", at: Chat.now()))
  }

  @Test("a replica that knows harmony-reply-claim refuses to call it, before sending anything")
  func replicaRefuses() async throws {
    let rig = try await WorkerRig(responses: [.stream(AnthropicWire.answer("Never"))])
    let replica = try await rig.harness.replica(Chat.owner, functions: ServerFunctions.make())
    await #expect(throws: FunctionFailure.noSuchFunction(Self.name)) {
      try await replica.mutate(name: Self.name, arguments: try Self.claim())
    }
    await rig.harness.close()
  }

  @Test("the server answers noSuchFunction to a client that sends harmony-reply-claim anyway")
  func serverRefuses() async throws {
    let rig = try await WorkerRig(responses: [.stream(AnthropicWire.answer("Never"))])
    let chat = try await rig.chat("c1")
    try await chat.send(command: "k1", message: "m1", text: "hi")

    // What a tampered app registers: the worker's mutation as if clients could call it.
    let app = try HarmonyFunctions.make()
    let tampered = try Functions(
      queries: app.queries, mutations: app.mutations + [MutationFunction(name: Self.name) { _, _, arguments in arguments }])
    let replica = try await rig.harness.replica(Chat.owner, functions: tampered)
    let number = try await replica.mutate(name: Self.name, arguments: try Self.claim())
    let events = try await rig.harness.sync(replica)

    guard case .done(_, let outcome)? = events.first(where: { if case .done(let done, _) = $0 { done == number } else { false } }) else {
      Issue.record("the server never answered")
      return
    }
    #expect(outcome == .failure(FunctionFailure.noSuchFunction(Self.name).localizedDescription))
    let command = try #require(try await rig.harness.find(CommandRecord.Key(owner: Chat.owner, command: "k1")))
    #expect(command.state == .queued)
    await rig.harness.close()
  }
}
