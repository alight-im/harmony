import Foundation
import HarmonyHSR
import Testing
import WAT

/// Wasmtime stops a cancelled run inside code that never calls the host,
/// through its epoch (PLUGIN_ARCHITECTURE.md, Engines). WasmKit sees a stop
/// only at an `hsr.call`.
@Suite("HSR Wasmtime interruption")
struct HSRWasmtimeInterruptionTests {
  @Test("stopping a script ends an endless loop", .enabled(if: HSRWasmEngine.preferred.description == "Wasmtime"))
  func stopEndsLoop() async throws {
    let module = try HSRWasmModule(
      bytes: Data(try wat2wasm(#"(module (func (export "_start") (loop br 0)))"#)), engine: .preferred)
    let folder = try HSRWasmEngineContractTests.temporaryFolder()
    defer { HSRWasmEngineContractTests.remove(folder) }
    let token = HSRCancellationToken()
    let router = HSRCapabilityRouter(workFolder: folder, timeoutSeconds: 120, cancellation: token)
    let started = ContinuousClock.now
    let run = Task { try await module.runWASI(in: folder, fuel: HSRWasmModule.defaultFuel, capabilities: router) }
    try await Task.sleep(for: .milliseconds(300))
    token.cancel()
    await #expect(throws: HSRWasmError.cancelled) { try await run.value }
    // The full budget is fifty seconds of computing; the stop lands within ticks.
    #expect(ContinuousClock.now - started < .seconds(5))
  }
}
