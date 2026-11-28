import Foundation
import HarmonyHSR
import Testing
import WAT

/// Every engine keeps the same host contract (PLUGIN_ARCHITECTURE.md,
/// Engines): the `hsr.call` buffer rules, the App plugin ABI, fuel and the
/// memory limit behave the same in Wasmtime and in WasmKit.
@Suite("HSR engine contract")
struct HSRWasmEngineContractTests {
  /// An App plugin whose `hsr_receive` forwards its request through
  /// `hsr.call` with a 512-byte response buffer and answers what came back.
  static let forwardingPlugin = """
    (module
      (import "hsr" "call" (func $call (param i32 i32 i32 i32) (result i32)))
      (memory (export "memory") 40)
      (global $next (mut i32) (i32.const 1024))
      (func (export "_start"))
      (func (export "hsr_alloc") (param $count i32) (result i32) (local $pointer i32)
        global.get $next
        local.set $pointer
        global.get $next
        local.get $count
        i32.add
        global.set $next
        local.get $pointer)
      (func (export "hsr_free") (param i32))
      (func (export "hsr_receive") (param $request i32) (param $length i32) (param $response i32) (param $capacity i32) (result i32)
        (call $call (local.get $request) (local.get $length) (local.get $response) (i32.const 512))))
    """

  @Test("an App plugin's hsr.call answer comes back through the ABI", arguments: HSRWasmEngine.available)
  func pluginAnswer(engine: HSRWasmEngine) throws {
    let module = try HSRWasmModule(bytes: Data(try wat2wasm(Self.forwardingPlugin)), engine: engine)
    var requests: [Data] = []
    let answer = try module.invokeHSRPlugin(appID: "alight", operation: "pages.list", payload: Data("{}".utf8)) {
      requests.append($0)
      return Data("pong".utf8)
    }
    #expect(String(decoding: answer, as: UTF8.self) == "pong")
    #expect(requests.count == 1)
    #expect(String(decoding: requests[0], as: UTF8.self).contains("pages.list"))
  }

  @Test("an answer over the buffer becomes a readable error", arguments: HSRWasmEngine.available)
  func oversizedAnswer(engine: HSRWasmEngine) throws {
    let module = try HSRWasmModule(bytes: Data(try wat2wasm(Self.forwardingPlugin)), engine: engine)
    let answer = try module.invokeHSRPlugin(appID: "alight", operation: "pages.list", payload: Data()) { _ in
      Data(repeating: 0x61, count: 1000)
    }
    let text = String(decoding: answer, as: UTF8.self)
    #expect(text.contains("The answer is 1000 bytes, over the 512 bytes one HSR call can return."), "\(text)")
  }

  @Test("a run out of fuel stops with the engine's reason", arguments: HSRWasmEngine.available)
  func fuelRunsOut(engine: HSRWasmEngine) async throws {
    let module = try HSRWasmModule(
      bytes: Data(try wat2wasm(#"(module (func (export "_start") (loop br 0)))"#)), engine: engine)
    let folder = try Self.temporaryFolder()
    defer { Self.remove(folder) }
    do {
      _ = try await module.runWASI(in: folder, fuel: 1_000_000)
      Issue.record("an endless loop finished on a million units of fuel")
    } catch HSRWasmError.scriptCrashed(let report) {
      #expect(report.hasPrefix("The script stopped: "), "\(report)")
    }
  }

  @Test("memory cannot grow past the limit", arguments: HSRWasmEngine.available)
  func memoryLimit(engine: HSRWasmEngine) async throws {
    // 5,000 pages are 312 MiB, over the 256 MiB limit: the grow fails with
    // -1 and the module exits normally; a grow that succeeded traps.
    let module = try HSRWasmModule(
      bytes: Data(
        try wat2wasm(
          """
          (module
            (memory (export "memory") 1)
            (func (export "_start")
              (if (i32.ne (memory.grow (i32.const 5000)) (i32.const -1)) (then unreachable))))
          """)), engine: engine)
    let folder = try Self.temporaryFolder()
    defer { Self.remove(folder) }
    #expect(try await module.runWASI(in: folder).isEmpty)
  }

  @Test("each engine's fuel cap is about fifty seconds of computing", arguments: HSRWasmEngine.available)
  func fuelCap(engine: HSRWasmEngine) {
    #expect(engine.maximumFuel == engine.fuelPerSecond * 50)
  }

  static func temporaryFolder() throws -> URL {
    let folder = URL.temporaryDirectory.appending(path: "hsr-engine-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
  }

  static func remove(_ folder: URL) {
    do { try FileManager.default.removeItem(at: folder) } catch {
      Issue.record("could not remove \(folder.path): \(error)")
    }
  }
}
