#if os(macOS) || os(Linux)
#if canImport(WasmKit)
import Foundation
import WasmKit
import WasmKitWASI

/// One WasmKit instance with its WASI bridge, for the length of one
/// ``HSRWasmKitModule/withInstance(_:_:)``.
struct HSRWasmKitInstance: HSRWasmInstance {
  /// The instantiated module.
  let instance: Instance
  /// The WASI bridge the instance's imports are linked to.
  let wasi: WASIBridgeToHost

  func start() throws -> UInt32 {
    try wasi.start(instance)
  }

  func exportsFunction(_ name: String) -> Bool {
    instance.exports[function: name] != nil
  }

  func call(_ name: String, _ arguments: [UInt32]) throws -> [UInt32] {
    guard let function = instance.exports[function: name] else { throw HSRWasmError.missingExport(name) }
    return try function(arguments.map { Value.i32($0) }).map { value in
      guard case .i32(let result) = value else { throw HSRWasmError.invalidResult(name) }
      return result
    }
  }

  var memory: (any HSRWasmGuestMemory)? {
    instance.exports[memory: "memory"].map(HSRWasmKitMemory.init)
  }
}
#endif
#endif
