import Foundation
import HarmonyCore
import KwiftDB
import Testing

@Suite("Video picker relay")
struct VideoRelayTests {
  @Test func onlyTheDirectPickerGetsAnAccountCall() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("ada")
    let at: Int64 = 1_763_000_000_000
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      try await rows.save(TunnelDeviceRecord(owner: "ada", device: "mac", name: "Mac",
        platform: .macOS, keyHash: "fixture", seen: at, created: at))
      try await rows.save(WorkFolderRecord(owner: "ada", folder: "w", path: "/work", device: "mac"))
      try await rows.save(ConversationRecord(owner: "ada", conversation: "discussion", title: "", kind: .work,
        folder: "/work", device: "mac", created: at, updated: at))
    }
    let request = try VideoWorkCall.encode(operation: "inspect", payload: Data([1]))
    for (name, source) in [("picker", nil), ("forward", "previous")] as [(String, String?)] {
      let id = try await replica.mutate(name: HarmonyMutationName.tunnelRelay.rawValue,
        arguments: try ValueEncoder().encode(TunnelRelay(call: name, machine: TunnelDeviceRecord.machine(of: "mac"),
          conversation: "discussion", request: request, timeout: 60, at: at, source: source)))
      let outcome = SyncHarness.outcome(id, in: try await harness.sync(replica))
      let record = try await harness.server.change { run in
        try await HarmonyRows(run).find(TunnelCallRecord.Key(owner: "ada", call: name))
      }
      if source == nil {
        #expect(outcome == .value(.text("picker")))
        #expect(record?.requester == .account)
        #expect(record?.folder == "/work")
      } else {
        #expect(record == nil)
      }
    }
    await harness.close()
  }

  @Test func rejectsCommandsAndLargePayloads() {
    #expect(throws: FunctionFailure.self) { try VideoWorkCall.encode(operation: "process.run", payload: Data([1])) }
    #expect(throws: FunctionFailure.self) { try VideoWorkCall.encode(operation: "inspect", payload: Data(count: 4097)) }
    #expect(throws: FunctionFailure.self) { try VideoWorkCall.decode(Data("unmarked".utf8)) }
  }
}
