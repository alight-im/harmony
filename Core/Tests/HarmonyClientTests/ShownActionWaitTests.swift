import Foundation
import HarmonyCore
import Kten
import KwiftDB
import Testing

@testable import HarmonyClient

/// What the app makes of a pressed button's answer, and of none.
@Suite("Waiting on a shown list's button")
struct ShownActionWaitTests {
  private struct Answer: Encodable {
    var error: String?
    var payload: Data?
  }

  private struct Result: Encodable {
    var exitCode: Int32
    var output: String
  }

  @Test("a command which failed says so with the end of its output")
  func failed() throws {
    let output = "BEGINNING" + String(repeating: "x", count: 500) + "THE END"
    let answer = Answer(payload: try KtenEncoder().encode(Result(exitCode: 3, output: output)))
    let failure = try #require(try ShownActionFailure(answer: try KtenEncoder().encode(answer)))
    let words = try #require(failure.errorDescription)
    #expect(words.contains("exit code 3") && words.hasSuffix("THE END"))
    #expect(!words.contains("BEGINNING"))
    let worked = Answer(payload: try KtenEncoder().encode(Result(exitCode: 0, output: "ok")))
    #expect(try ShownActionFailure(answer: try KtenEncoder().encode(worked)) == nil)
    let other = Answer(payload: try KtenEncoder().encode(true))
    #expect(try ShownActionFailure(answer: try KtenEncoder().encode(other)) == nil)
    let refused = Answer(error: "no")
    #expect(try ShownActionFailure(answer: try KtenEncoder().encode(refused)) == .refused("no"))
  }

  @Test("a press nobody answered in time is cancelled", .timeLimit(.minutes(1)))
  func cancelled() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    let now = HarmonyConnection.millisecondsNow()
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      try await rows.save(TunnelDeviceRecord(
        owner: ClientHarness.account, device: "mac", name: "mac", platform: .macOS, keyHash: "h", seen: now, created: now))
      var script = TunnelCallRecord(
        owner: ClientHarness.account, call: "script", device: "mac", conversation: "chat",
        input: TunnelCallInput(tool: .runScript, script: "Show(machines)"), folder: "/work", state: .done,
        created: now, updated: now)
      let action = ShownList.Action(
        name: "Stop", isDestructive: true, app: "aws", operation: "stop", machine: TunnelDeviceRecord.machine(of: "mac"),
        request: Data([7]))
      script.shown = [
        ShownList(title: nil, columns: [], rows: [.init(cells: [], group: nil, details: [], actions: [action])], total: 1)
      ]
      try await rows.save(script)
    }
    try await harness.running {
      await #expect(throws: (any Error).self) {
        try await harness.connection.press(
          ShownActionPress(
            call: "pressed", source: ShownList.Source(call: "script", list: 0), row: 0, action: 0, at: now),
          within: .seconds(2))
      }
    }
    let call = try await harness.server.change { run in
      try await HarmonyRows(run).find(TunnelCallRecord.Key(owner: ClientHarness.account, call: "pressed"))
    }
    #expect(call?.state == .cancelled)
  }
}
