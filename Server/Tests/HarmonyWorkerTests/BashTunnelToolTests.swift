import Foundation
import HarmonyCore
import KwiftDB
import Kten
import Testing

@testable import HarmonyWorker

/// Bash mode's `bash` tool runs nothing on the server: each command is a
/// tunnel call to the conversation's computer (docs/BASH_MODE.md).
@Suite("Bash tool through the tunnel")
struct BashTunnelToolTests {
  static let owner = "ada"
  static let device = "mac1"
  static let folder = "/Users/ada/project"

  /// Tunnel tools for conversation `c1` on ``device`` in ``folder``, with the
  /// device last seen at `seen`.
  static func tunnel(_ harness: SyncHarness, seen: Int64?) async throws -> TunnelTools {
    let now = Int64(Date().timeIntervalSince1970 * 1000)
    try await harness.server.change { run in
      try await HarmonyRows(run).save(TunnelDeviceRecord(
        owner: owner, device: device, name: "Mac", platform: .macOS, keyHash: "hash",
        seen: seen.map { now - $0 }, created: now))
    }
    return TunnelTools(
      owner: owner, conversation: "c1", device: device, folder: folder, offersV4APatch: false,
      database: harness.database, server: harness.server)
  }

  /// The one tunnel call the conversation has, once it is there.
  static func onlyCall(_ harness: SyncHarness) async throws -> TunnelCallRecord {
    var found: TunnelCallRecord?
    try await Eventually.until("the bash tunnel call") {
      found = try await harness.server.change { run in
        try await HarmonyRows(run).all(TunnelCallRecord.self, where: [.equals("owner", owner)]).first
      }
      return found != nil
    }
    return try #require(found)
  }

  /// Sets the call's state and output as the computer's agent would.
  static func agentWrites(_ harness: SyncHarness, call: String, state: TunnelCallState, output: String) async throws {
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      guard var record = try await rows.find(TunnelCallRecord.Key(owner: owner, call: call)) else { return }
      record.state = state
      record.output = output
      try await rows.save(record)
    }
  }

  @Test("a command becomes a bash tunnel call whose live output streams as progress", .timeLimit(.minutes(1)))
  func commandRunsOnTheComputer() async throws {
    let harness = try await SyncHarness()
    let tunnel = try await Self.tunnel(harness, seen: 0)
    let (chunks, progress) = AsyncStream.makeStream(of: String.self)
    var reported = chunks.makeAsyncIterator()
    let tool = BashTools.bash(on: tunnel)
    async let answer = tool.call(
      arguments: .object(["command": .string("ls -la"), "timeout": .signed(5)]),
      progress: { progress.yield($0) })

    let call = try await Self.onlyCall(harness)
    #expect(call.input.tool == TunnelTool.bash.rawValue)
    #expect(call.input.command == "ls -la")
    #expect(call.input.timeout == 5)
    #expect(call.folder == Self.folder)
    #expect(call.device == Self.device)

    try await Self.agentWrites(harness, call: call.call, state: .running, output: "first\n")
    #expect(await reported.next() == "first\n")
    try await Self.agentWrites(harness, call: call.call, state: .running, output: "first\nsecond\n")
    #expect(await reported.next() == "second\n")
    try await Self.agentWrites(harness, call: call.call, state: .done, output: "exit 0\nfirst\nsecond\n")

    #expect(try await answer == .string("exit 0\nfirst\nsecond\n"))
    await harness.close()
  }

  @Test("an offline computer answers the tunnel's offline text and gets no call", .timeLimit(.minutes(1)))
  func offlineComputer() async throws {
    let harness = try await SyncHarness()
    let tunnel = try await Self.tunnel(harness, seen: 120_000)
    let answer = try await BashTools.bash(on: tunnel).call(
      arguments: .object(["command": .string("uptime")]), progress: { _ in })
    #expect(answer == .string(TunnelTools.offline))
    let calls = try await harness.server.change { run in
      try await HarmonyRows(run).all(TunnelCallRecord.self, where: [])
    }
    #expect(calls.isEmpty)
    await harness.close()
  }

  @Test("a conversation without a computer answers so and runs nothing")
  func noComputer() async throws {
    let answer = try await BashTools.bash(on: nil).call(
      arguments: .object(["command": .string("uptime")]), progress: { _ in })
    #expect(answer == .string(BashTools.noComputerResult))
  }

  @Test("a bash call is never a background job")
  func notAScriptCall() {
    let input = TunnelCallInput(tool: .bash, command: "true")
    let record = TunnelCallRecord(
      owner: Self.owner, call: "c", device: Self.device, conversation: "c1", input: input, folder: Self.folder,
      created: 0, updated: 0)
    #expect(!record.isScriptCall)
  }
}
