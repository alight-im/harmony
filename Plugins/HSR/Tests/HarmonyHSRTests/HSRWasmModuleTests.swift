import Foundation
import HarmonyHSR
import Testing
import WAT

@Suite("HSR WebAssembly modules")
struct HSRWasmModuleTests {
  @Test("runs an exported function from a prebuilt module")
  func invokesExport() throws {
    let bytes = try wat2wasm("""
      (module
        (func (export "hsr_run") (param i32) (result i32)
          local.get 0
          i32.const 1
          i32.add))
      """)
    let module = try HSRWasmModule(bytes: Data(bytes))
    #expect(try module.invoke("hsr_run", arguments: [41]) == 42)
  }

  @Test("rejects a binary without the WebAssembly header")
  func rejectsInvalidModule() {
    #expect(throws: HSRWasmError.invalidModule) {
      try HSRWasmModule(bytes: Data([0, 1, 2]))
    }
  }

  @Test("runs a WASI module with the selected folder as its only preopen")
  func runsWASI() async throws {
    let bytes = try wat2wasm("(module (func (export \"_start\")))")
    let module = try HSRWasmModule(bytes: Data(bytes))
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer {
      do {
        try FileManager.default.removeItem(at: folder)
      } catch {
        Issue.record("could not remove \(folder.path): \(error)")
      }
    }
    #expect(try await module.runWASI(in: folder).isEmpty)
  }
}
