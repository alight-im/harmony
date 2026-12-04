#if os(macOS) || os(Linux)
#if canImport(CWasmtime)
import CWasmtime
import Foundation

/// What Wasmtime's C callbacks of one store reach: the `hsr.call` handler,
/// the output and the cancellation token, and the Swift error a callback
/// stopped the run with.
///
/// Wasmtime gets it as an unretained pointer; ``HSRWasmtimeModule`` keeps it
/// alive for as long as the store exists. It is used only on the thread that
/// runs the store, so it is not `Sendable`.
final class HSRWasmtimeRunState {
  /// Answers `hsr.call`; nil when the import is not linked.
  let hostCall: HSRWasmHostCall?
  /// Checked when the engine's epoch advances, so a stopped run ends even
  /// inside a loop that never calls the host.
  let cancellation: HSRCancellationToken
  /// Where standard output and standard error go.
  let output: FileHandle?
  /// The error a callback stopped the run with, thrown in place of the trap
  /// Wasmtime reports for it.
  var failure: (any Error)?

  init(setup: HSRWasmInstanceSetup) {
    hostCall = setup.hostCall
    cancellation = setup.cancellation
    output = setup.output
  }

  /// The error to throw for a run Wasmtime ended with `wasmtimeError`: the
  /// callback's own failure when one stopped it.
  func error(for wasmtimeError: HSRWasmtimeError) -> any Error {
    failure ?? wasmtimeError
  }

  /// Throws what a callback failed at when the module went on and ended
  /// normally: Swift's `print` ignores a refused write, so output that was
  /// lost would otherwise look like a script that printed nothing.
  func throwUnreportedFailure() throws {
    if let failure { throw failure }
  }

  /// The pointer Wasmtime hands back to the callbacks.
  var pointer: UnsafeMutableRawPointer { Unmanaged.passUnretained(self).toOpaque() }

  /// The state behind a callback's pointer.
  static func from(_ pointer: UnsafeMutableRawPointer?) -> HSRWasmtimeRunState? {
    pointer.map { Unmanaged<HSRWasmtimeRunState>.fromOpaque($0).takeUnretainedValue() }
  }

  /// The `hsr.call` import's body: reads the four `i32` arguments, answers
  /// through ``HSRWasmHostCall``, and turns a thrown error into a trap,
  /// keeping the error to throw.
  static let hostCallCallback: wasmtime_func_callback_t = { environment, caller, arguments, argumentCount, results, resultCount in
    guard let state = from(environment), let hostCall = state.hostCall, let results, resultCount == 1 else {
      return wasmtime_trap_new("hsr.call has no host", 20)
    }
    let values = (0..<argumentCount).map { UInt32(bitPattern: arguments![$0].of.i32) }
    var item = wasmtime_extern_t()
    var memory: HSRWasmtimeMemory?
    if let caller, let context = wasmtime_caller_context(caller),
      wasmtime_caller_export_get(caller, "memory", 6, &item)
    {
      if item.kind == wasmtime_extern_kind_t(WASMTIME_EXTERN_MEMORY) {
        memory = HSRWasmtimeMemory(context: context, memory: item.of.memory)
      }
      wasmtime_extern_delete(&item)
    }
    do {
      let length = try hostCall.handle(values, memory: memory)
      results[0].kind = wasmtime_valkind_t(WASMTIME_I32)
      results[0].of.i32 = Int32(bitPattern: length)
      return nil
    } catch {
      state.failure = error
      let message = "\(error)"
      return wasmtime_trap_new(message, message.utf8.count)
    }
  }

  /// Runs when the engine's epoch passes the store's deadline: ends a
  /// cancelled run, or lets it go on until the next tick.
  static let epochCallback:
    @convention(c) (
      OpaquePointer?, UnsafeMutableRawPointer?, UnsafeMutablePointer<UInt64>?,
      UnsafeMutablePointer<wasmtime_update_deadline_kind_t>?
    ) -> OpaquePointer? = { _, data, delta, kind in
      guard let state = from(data) else { return wasmtime_error_new("The HSR run has no state.") }
      if state.cancellation.isCancelled {
        state.failure = HSRWasmError.cancelled
        return wasmtime_error_new("The HSR operation was cancelled.")
      }
      delta?.pointee = 1
      kind?.pointee = wasmtime_update_deadline_kind_t(WASMTIME_UPDATE_DEADLINE_CONTINUE)
      return nil
    }

  /// Standard output's and standard error's sink: writes each chunk to
  /// ``output``. A failed write ends the module's write with `EIO` and is
  /// kept as the run's failure.
  static let outputCallback: @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<UInt8>?, Int) -> Int = {
    data, bytes, count in
    guard let state = from(data), let output = state.output, let bytes else { return count }
    do {
      try output.write(contentsOf: UnsafeBufferPointer(start: bytes, count: count))
      return count
    } catch {
      state.failure = error
      return -5
    }
  }
}
#endif
#endif
