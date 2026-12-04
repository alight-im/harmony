#if os(macOS) || os(Linux)
import Foundation

/// The host side of the `hsr.call` import, ABI version 1
/// (PLUGIN_ARCHITECTURE.md, HSR and Work).
///
/// The module calls `hsr.call(request, requestLength, response,
/// responseCapacity)`: the host reads the request from the module's memory,
/// answers it, writes the answer into the response buffer and returns its
/// length, or `UInt32.max` for a call outside the ABI's bounds. An answer
/// too big for the buffer is kept (``HSRPendingAnswer``) and the call gets
/// ``HSRWasmModule/oversizedAnswer(size:capacity:pending:)`` instead, naming
/// its size; the module collects it with
/// ``HSRHostResponse/collectPendingRequest`` and a buffer that size.
struct HSRWasmHostCall {
  /// Answers one request's bytes. It runs on the instance's thread.
  let answer: (Data) -> Data
  /// Checked before and after each call: a stopped run throws
  /// ``HSRWasmError/cancelled`` out of the module.
  let cancellation: HSRCancellationToken
  /// The answer too big for the last call's buffer, until it is collected.
  let pending = HSRPendingAnswer()

  /// The largest request one call may carry.
  static let maximumRequestBytes: UInt32 = 256 * 1024
  /// The largest response buffer one call may offer: room for the largest
  /// answer a module may collect.
  static let maximumResponseBytes: UInt32 = 64 * 1024 * 1024
  /// The largest answer kept for a module to collect; a bigger one is an
  /// error asking for less.
  static let maximumPendingBytes = 64 * 1024 * 1024
  /// What a call outside the ABI's bounds returns.
  static let failure = UInt32.max

  /// Handles one call with the module's four `i32` arguments.
  ///
  /// - Throws: ``HSRWasmError/cancelled`` when the run was stopped, or the
  ///   encoder's error for the answer that replaces one too big.
  func handle(_ arguments: [UInt32], memory: HSRWasmtimeMemory?) throws -> UInt32 {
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
    if request == HSRHostResponse.collectPendingRequest {
      // The module came back with a buffer big enough for the kept answer.
      guard let kept = pending.data, kept.count <= Int(responseCapacity) else { return Self.failure }
      pending.data = nil
      memory.write(kept, at: responseOffset)
      return UInt32(kept.count)
    }
    pending.data = nil
    var response = answer(request)
    guard !cancellation.isCancelled else { throw HSRWasmError.cancelled }
    // An answer too big for the module's buffer is kept for it to collect,
    // and the call gets an error the module can read, naming the size: a
    // module that knows `pending` collects it, an older one reports why.
    if response.count > Int(responseCapacity) {
      let keeps = response.count <= Self.maximumPendingBytes
      if keeps { pending.data = response }
      response = try HSRWasmModule.oversizedAnswer(
        size: response.count, capacity: Int(responseCapacity), pending: keeps)
      guard response.count <= Int(responseCapacity) else { return Self.failure }
    }
    memory.write(response, at: responseOffset)
    return UInt32(response.count)
  }
}
#endif
