#if os(macOS) || os(Linux)
import Foundation

/// The host side of the `hsr.call` import, ABI version 1, the same in every
/// engine (PLUGIN_ARCHITECTURE.md, HSR and Work).
///
/// The module calls `hsr.call(request, requestLength, response,
/// responseCapacity)`: the host reads the request from the module's memory,
/// answers it, writes the answer into the response buffer and returns its
/// length, or `UInt32.max` for a call outside the ABI's bounds. An answer
/// too big for the buffer becomes ``HSRWasmModule/oversizedAnswer(size:capacity:)``.
struct HSRWasmHostCall {
  /// Answers one request's bytes. It runs on the instance's thread.
  let answer: (Data) -> Data
  /// Checked before and after each call: a stopped run throws
  /// ``HSRWasmError/cancelled`` out of the module.
  let cancellation: HSRCancellationToken

  /// The largest request one call may carry.
  static let maximumRequestBytes: UInt32 = 256 * 1024
  /// The largest response buffer one call may offer.
  static let maximumResponseBytes: UInt32 = 1024 * 1024
  /// What a call outside the ABI's bounds returns.
  static let failure = UInt32.max

  /// Handles one call with the module's four `i32` arguments.
  ///
  /// - Throws: ``HSRWasmError/cancelled`` when the run was stopped.
  func handle(_ arguments: [UInt32], memory: (any HSRWasmGuestMemory)?) throws -> UInt32 {
    guard !cancellation.isCancelled else { throw HSRWasmError.cancelled }
    guard arguments.count == 4, let memory else { return Self.failure }
    let requestOffset = arguments[0]
    let requestLength = arguments[1]
    let responseOffset = arguments[2]
    let responseCapacity = arguments[3]
    guard requestLength <= Self.maximumRequestBytes, responseCapacity <= Self.maximumResponseBytes,
      UInt64(requestOffset) + UInt64(requestLength) <= UInt64(memory.byteCount),
      UInt64(responseOffset) + UInt64(responseCapacity) <= UInt64(memory.byteCount)
    else { return Self.failure }
    let request = memory.read(offset: requestOffset, count: Int(requestLength))
    var response = answer(request)
    guard !cancellation.isCancelled else { throw HSRWasmError.cancelled }
    // An answer too big for the script's buffer comes back as an error
    // the script can read, saying why, instead of a bare failure code.
    if response.count > Int(responseCapacity) {
      response = HSRWasmModule.oversizedAnswer(size: response.count, capacity: Int(responseCapacity))
      guard response.count <= Int(responseCapacity) else { return Self.failure }
    }
    memory.write(response, at: responseOffset)
    return UInt32(response.count)
  }
}
#endif
