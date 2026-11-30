import Foundation
import HarmonyHSR
import Testing

/// Wasmtime keeps HSR's host contract (PLUGIN_ARCHITECTURE.md, Engine): the
/// `hsr.call` buffer rules, the App plugin ABI, fuel and the memory limit.
@Suite("HSR Wasmtime contract")
struct HSRWasmtimeContractTests {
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

  @Test("an App plugin's hsr.call answer comes back through the ABI")
  func pluginAnswer() throws {
    let module = try HSRWasmModule(bytes: Data(try wat2wasm(Self.forwardingPlugin)))
    var requests: [Data] = []
    let answer = try module.invokeHSRPlugin(appID: "notes", operation: "pages.list", payload: Data("{}".utf8)) {
      requests.append($0)
      return Data("pong".utf8)
    }
    #expect(String(decoding: answer, as: UTF8.self) == "pong")
    #expect(requests.count == 1)
    #expect(String(decoding: requests[0], as: UTF8.self).contains("pages.list"))
  }

  @Test("an answer over the buffer is kept and named with its size")
  func oversizedAnswer() throws {
    let module = try HSRWasmModule(bytes: Data(try wat2wasm(Self.forwardingPlugin)))
    let answer = try module.invokeHSRPlugin(appID: "notes", operation: "pages.list", payload: Data()) { _ in
      Data(repeating: 0x61, count: 1000)
    }
    let text = String(decoding: answer, as: UTF8.self)
    // The host keeps it for `hsr:collect-pending-answer` (PLUGIN_ARCHITECTURE.md, Engine).
    #expect(text.contains("The answer is 1000 bytes, over the 512 bytes this module's buffer holds"), "\(text)")
    #expect(text.contains("\"pending\":1000"), "\(text)")
  }

  @Test("a run out of fuel stops with Wasmtime's reason")
  func fuelRunsOut() async throws {
    let module = try HSRWasmModule(bytes: Data(try wat2wasm(#"(module (func (export "_start") (loop br 0)))"#)))
    let folder = try Self.temporaryFolder()
    defer { Self.remove(folder) }
    do {
      _ = try await module.runWASI(in: folder, fuel: 1_000_000)
      Issue.record("an endless loop finished on a million units of fuel")
    } catch HSRWasmError.scriptCrashed(let report) {
      #expect(report.hasPrefix("The script stopped: "), "\(report)")
    }
  }

  @Test("a trap says what the script did, not Wasmtime's frame addresses")
  func trapReport() async throws {
    // What a Swift fatal error ends a script with: `unreachable`.
    let module = try HSRWasmModule(bytes: Data(try wat2wasm(#"(module (func (export "_start") unreachable))"#)))
    let folder = try Self.temporaryFolder()
    defer { Self.remove(folder) }
    do {
      _ = try await module.runWASI(in: folder)
      Issue.record("a module that only traps finished")
    } catch HSRWasmError.scriptCrashed(let report) {
      #expect(report.hasPrefix("The script stopped: its own code hit a Swift runtime error"), "\(report)")
      #expect(!report.contains("wasm backtrace"), "\(report)")
    }
  }

  @Test("memory cannot grow past the limit")
  func memoryLimit() async throws {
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
          """)))
    let folder = try Self.temporaryFolder()
    defer { Self.remove(folder) }
    #expect(try await module.runWASI(in: folder).isEmpty)
  }

  @Test("the fuel cap is about fifty seconds of computing")
  func fuelCap() {
    #expect(HSRWasmModule.defaultFuel == HSRWasmModule.fuelPerSecond * 50)
  }

  static func temporaryFolder() throws -> URL {
    let folder = URL.temporaryDirectory.appending(path: "hsr-wasmtime-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
  }

  static func remove(_ folder: URL) {
    do { try FileManager.default.removeItem(at: folder) } catch {
      Issue.record("could not remove \(folder.path): \(error)")
    }
  }
}
