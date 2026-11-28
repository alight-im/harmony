#if os(macOS) || os(Linux)
#if canImport(WasmKit)
import Foundation
import WasmKit

/// Holds a WasmKit store's memory and tables to HSR's limits.
final class HSRWasmKitResourceLimiter: ResourceLimiter, Sendable {
  /// The most a memory may grow to.
  let memoryBytes: Int

  init(memoryBytes: Int) { self.memoryBytes = memoryBytes }

  func limitMemoryGrowth(to desired: Int) throws -> Bool { desired <= memoryBytes }

  func limitTableGrowth(to desired: Int) throws -> Bool { desired <= HSRWasmModule.maximumTableElements }
}
#endif
#endif
