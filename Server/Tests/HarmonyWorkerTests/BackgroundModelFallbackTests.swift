import Foundation
import HarmonyCore
@testable import HarmonyWorker
import KwiftDB
import ModelBoard
import Testing

/// A background job that fails on the background model runs once more on the
/// fallback model (docs/DATA.md, Background and fallback models).
@Suite("Background model fallback")
struct BackgroundModelFallbackTests {
  static let background = ModelRoute(provider: "anthropic", model: "background-model")
  static let fallback = ModelRoute(provider: "anthropic", model: "fallback-model")

  /// A rig whose first model request fails as a revoked login does, and
  /// whose second answers; memory written before personalities, so the
  /// librarian rewrites it at once.
  private func rig(fallback: ModelRoute?) async throws -> WorkerRig {
    let rig = try await WorkerRig(responses: [
      .status(400, body: #"{"type":"error","error":{"type":"authentication_error","message":"login revoked"}}"#),
      .stream(AnthropicWire.answer("WARM PROFILE")),
    ])
    try await rig.harness.server.change { run in
      let rows = HarmonyRows(run)
      try await rows.save(MemoryDocumentRecord(owner: Chat.owner, document: "COLD PROFILE", version: 3, updated: Chat.now()))
      try await rows.save(PreferencesRecord(
        owner: Chat.owner, fallbackModel: fallback, backgroundModel: Self.background, updated: Chat.now()))
    }
    return rig
  }

  /// The rig's model under the remote id the route names, so each request
  /// body says which model the librarian chose.
  static func model(for route: ModelRoute?) -> ModelBoard.Model {
    ModelBoard.Model(
      identity: WorkerRig.model.identity,
      capabilities: WorkerRig.model.capabilities,
      remoteIDs: [RemoteModelID(service: .anthropic, protocol: .anthropic, region: .global, id: route?.model ?? "default-model")])
  }

  private func librarian(_ rig: WorkerRig) throws -> MemoryLibrarian {
    try MemoryLibrarian(
      server: rig.harness.server,
      database: rig.harness.database,
      harness: rig.agent,
      prompts: AgentPromptLibrary.loadMemoryPrompts(),
      model: { route in Self.model(for: route) },
      now: { Chat.now() })
  }

  @Test("a revoice that fails on the background model is written by the fallback model")
  func failedJobRunsOnFallback() async throws {
    let rig = try await rig(fallback: Self.fallback)
    let librarian = try librarian(rig)
    try await withThrowingDiscardingTaskGroup { group in
      group.addTask { await librarian.run() }
      defer { group.cancelAll() }
      try await Eventually.until("memory to be revoiced on the fallback model", deadline: .seconds(3)) {
        try await rig.harness.find(MemoryDocumentRecord.Key(owner: Chat.owner))?.document == "WARM PROFILE"
      }
    }
    let bodies = await rig.provider.bodies
    #expect(bodies.count == 2)
    #expect(bodies.first?.contains("background-model") == true)
    #expect(bodies.last?.contains("fallback-model") == true)
    await rig.harness.close()
  }

  @Test("without a different fallback model the failure stands")
  func noFallbackKeepsFailure() async throws {
    let rig = try await rig(fallback: Self.background)
    let librarian = try librarian(rig)
    try await withThrowingDiscardingTaskGroup { group in
      group.addTask { await librarian.run() }
      defer { group.cancelAll() }
      try await Eventually.until("the revoice to be tried", deadline: .seconds(3)) {
        await !rig.provider.bodies.isEmpty
      }
      try await Task.sleep(for: .milliseconds(300))
    }
    #expect(try await rig.harness.find(MemoryDocumentRecord.Key(owner: Chat.owner))?.document == "COLD PROFILE")
    #expect(await rig.provider.bodies.allSatisfy { !$0.contains("fallback-model") })
    await rig.harness.close()
  }
}
