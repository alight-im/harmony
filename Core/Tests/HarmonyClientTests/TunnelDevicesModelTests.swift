import HarmonyCore
import Observation
import Synchronization
import Testing

@testable import HarmonyClient

@MainActor
@Suite("Tunnel devices model")
struct TunnelDevicesModelTests {
  private func device(_ id: String, name: String, seen: Int64) -> TunnelDevice {
    TunnelDevice(
      TunnelDeviceRecord(owner: "owner", device: id, name: name, platform: .macOS, keyHash: "", seen: seen, created: 1))
  }

  /// Whether taking in `devices` tells a reader of the names of a change.
  private func changesNames(_ model: TunnelDevicesModel, _ devices: [TunnelDevice]) -> Bool {
    let changed = Mutex(false)
    withObservationTracking {
      _ = model.names
      _ = model.isSynced
    } onChange: {
      changed.withLock { $0 = true }
    }
    model.receive(devices, isSynced: true)
    return changed.withLock { $0 }
  }

  @Test func aComputerSayingItRunsLeavesTheNamesAlone() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    let model = TunnelDevicesModel(connection: harness.connection)
    #expect(changesNames(model, [device("a", name: "Mac", seen: 1)]))
    #expect(!changesNames(model, [device("a", name: "Mac", seen: 20_001)]))
    #expect(model.device("a")?.seen == 20_001)
    #expect(changesNames(model, [device("a", name: "Studio", seen: 20_001)]))
    #expect(changesNames(model, []))
    #expect(model.names.isEmpty)
  }
}
