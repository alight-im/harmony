import Foundation
import HarmonyCore
import KwiftDB
import Kten
import Synchronization
import Testing

@testable import HarmonyWorker

/// A computer whose tunnel still looks online (its last `seen` is recent) but
/// whose connection is gone never claims the calls sent to it. The reply must
/// not wait out each call's whole timeout: an unclaimed call is cancelled and
/// answered as offline (docs/DATA.md, Tunnel).
@Suite("Unclaimed tunnel calls")
struct UnclaimedTunnelCallTests {
  /// A clock the test moves forward by hand, on top of the real time.
  final class Skew: Sendable {
    private let offset = Atomic<Int64>(0)
    func advance(milliseconds: Int64) { offset.add(milliseconds, ordering: .relaxed) }
    var now: Int64 { Int64(Date().timeIntervalSince1970 * 1000) + offset.load(ordering: .relaxed) }
  }

  /// Tunnel tools whose computer was seen just now, on `skew`'s clock.
  static func tunnel(_ harness: SyncHarness, skew: Skew) async throws -> TunnelTools {
    var tunnel = try await BashTunnelToolTests.tunnel(harness, seen: 0)
    tunnel.now = { skew.now }
    return tunnel
  }

  @Test("a command the computer never claims answers offline and is cancelled", .timeLimit(.minutes(1)))
  func unclaimedCommand() async throws {
    let harness = try await SyncHarness()
    let skew = Skew()
    let tunnel = try await Self.tunnel(harness, skew: skew)
    async let answer = BashTools.bash(on: tunnel).call(
      arguments: .object(["command": .string("uptime"), "timeout": .signed(600)]), progress: { _ in })

    let call = try await BashTunnelToolTests.onlyCall(harness)
    // Nothing claims it; the claim window passes long before its timeout.
    skew.advance(milliseconds: (TunnelTools.claimWindow + 1) * 1000)

    #expect(try await answer == .string(TunnelTools.offline))
    let after = try await harness.server.change { run in
      try await HarmonyRows(run).find(TunnelCallRecord.Key(owner: BashTunnelToolTests.owner, call: call.call))
    }
    #expect(after?.state == .cancelled)
    await harness.close()
  }

  @Test("a script the computer never claims answers offline instead of becoming a job", .timeLimit(.minutes(1)))
  func unclaimedScript() async throws {
    let harness = try await SyncHarness()
    let skew = Skew()
    let tunnel = try await Self.tunnel(harness, skew: skew)
    async let answer = tunnel.run(TunnelCallInput(tool: .runScript, script: "print(1)", timeout: 600))

    _ = try await BashTunnelToolTests.onlyCall(harness)
    skew.advance(milliseconds: (TunnelTools.claimWindow + 1) * 1000)

    #expect(try await answer == TunnelTools.offline)
    await harness.close()
  }

  @Test("a call the computer claimed keeps running past the claim window", .timeLimit(.minutes(1)))
  func claimedCommand() async throws {
    let harness = try await SyncHarness()
    let skew = Skew()
    let tunnel = try await Self.tunnel(harness, skew: skew)
    async let answer = BashTools.bash(on: tunnel).call(
      arguments: .object(["command": .string("make"), "timeout": .signed(600)]), progress: { _ in })

    let call = try await BashTunnelToolTests.onlyCall(harness)
    try await BashTunnelToolTests.agentWrites(harness, call: call.call, state: .running, output: "")
    skew.advance(milliseconds: (TunnelTools.claimWindow + 1) * 1000)
    // Long enough for several polls past the window.
    try await Task.sleep(for: TunnelTools.pollInterval * 4)
    try await BashTunnelToolTests.agentWrites(harness, call: call.call, state: .done, output: "built")

    #expect(try await answer == .string("built"))
    await harness.close()
  }
}
